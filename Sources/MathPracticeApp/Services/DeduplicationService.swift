//  DeduplicationService.swift
//  The thin SwiftData shell around `DedupeResolution`.
//
//  SwiftData with CloudKit cannot express a unique constraint, so sync can and will deliver
//  the same logical record more than once under different object identities. This service
//  listens for remote changes, asks core which records to keep, and deletes the rest.
//
//  All of the decision-making lives in `MathPracticeCore.DedupeResolution` and is unit
//  tested there. Everything here is fetch, delete, save — and it is idempotent, so running
//  it on an already-clean store is a no-op.
//
//  A remote change is also the moment synced records from another device become visible,
//  so after every remote-change pass the service tells its owner (`onRemoteChangeProcessed`)
//  — that is what makes `AppModel` reload instead of serving a stale fold until the user
//  happens to record something locally.

import Combine
import CoreData
import Foundation
import MathPracticeCore
import SwiftData

@MainActor
final class DeduplicationService {
    private let context: ModelContext
    private let save: ContextSave
    private var subscription: AnyCancellable?

    /// What the last pass removed, per record type. Surfaced in Settings for confidence.
    private(set) var lastPassRemoved: [String: Int] = [:]
    /// Why the last pass failed, if it did. Cleared by the next successful pass.
    private(set) var lastPassError: String?

    /// Called on the main actor after every remote-change pass, successful or not, so the
    /// owner can re-read the store. Set by `AppModel`.
    var onRemoteChangeProcessed: (@MainActor () -> Void)?

    init(context: ModelContext, save: @escaping ContextSave = ContextSaving.live) {
        self.context = context
        self.save = save
    }

    /// Starts listening. Every CloudKit import ends in a remote-change notification, which
    /// is exactly when a duplicate can first become visible. An import arrives as a burst of
    /// notifications, so they are coalesced into one pass.
    func start() {
        subscription = NotificationCenter.default
            .publisher(for: .NSPersistentStoreRemoteChange)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleRemoteChange()
                }
            }
        runPassReportingErrors()
    }

    /// One remote change: collapse duplicates, then let the owner reload what synced in.
    func handleRemoteChange() {
        runPassReportingErrors()
        onRemoteChangeProcessed?()
    }

    /// Runs a pass, recording a failure in `lastPassError` rather than throwing.
    @discardableResult
    func runPassReportingErrors() -> Int {
        do {
            let removed = try runPass()
            lastPassError = nil
            return removed
        } catch {
            lastPassError = error.localizedDescription
            return 0
        }
    }

    func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// One idempotent pass over every syncable record type. All or nothing: a failed fetch
    /// or save rolls back every deletion and merge of the pass and throws.
    @discardableResult
    func runPass() throws -> Int {
        var removed: [String: Int] = [:]
        do {
            removed["events"] = try collapse(FetchDescriptor<EventRecord>())
            removed["worksheets"] = try collapse(FetchDescriptor<WorksheetRecord>())
            removed["worksheetQuestions"] = try collapse(FetchDescriptor<WorksheetQuestionRecord>())
            removed["packs"] = try collapse(FetchDescriptor<PackRecord>())
            removed["packProblems"] = try collapse(FetchDescriptor<PackProblemRecord>())
            removed["keyProblems"] = try collapseKeyProblems()
        } catch {
            context.rollback()
            throw error
        }

        let total = removed.values.reduce(0, +)
        if total > 0 {
            try context.commit(using: save)
        }
        lastPassRemoved = removed
        return total
    }

    /// Fetches one record type, asks core for the plan, and deletes what core rejected.
    private func collapse<Record>(_ descriptor: FetchDescriptor<Record>) throws -> Int
    where Record: PersistentModel & Deduplicable {
        let records = try context.fetchOrThrow(descriptor)
        guard !records.isEmpty else { return 0 }
        let redundant = Self.resolve(records).redundant
        for record in redundant {
            context.delete(record)
        }
        return redundant.count
    }

    /// Core's plan, with "redundant" decided by object identity: every fetched record that is
    /// not one of the survivors. Core compares `recordID`s, which is right for the pure values
    /// it is tested on — but packs, pack problems and Key problems derive their `recordID`
    /// from the dedupe key itself, so every copy shares it and core's filter used to report
    /// none of them as redundant: those duplicates were never removed at all.
    static func resolve<Record>(_ records: [Record]) -> (survivors: [Record], redundant: [Record])
    where Record: PersistentModel & Deduplicable {
        let survivors = DedupeResolution.plan(for: records).survivors
        let kept = Set(survivors.map(ObjectIdentifier.init))
        return (survivors, records.filter { !kept.contains(ObjectIdentifier($0)) })
    }

    /// Key problems collapse like everything else, except that the survivor first takes on
    /// the star and notes of every copy it replaces — two devices annotating the same problem
    /// offline must not lose one device's note to the tiebreak.
    private func collapseKeyProblems() throws -> Int {
        let records = try context.fetchOrThrow(FetchDescriptor<KeyProblemRecord>())
        guard !records.isEmpty else { return 0 }
        let plan = Self.resolve(records)
        guard !plan.redundant.isEmpty else { return 0 }

        let groups = Dictionary(grouping: records, by: \.dedupeKey)
        for survivor in plan.survivors {
            guard let group = groups[survivor.dedupeKey], group.count > 1 else { continue }
            let merged = KeyAnnotationMerge.merge(group.map(\.annotation))
            if survivor.note != merged.note { survivor.note = merged.note }
            if survivor.isKey != merged.isKey { survivor.isKey = merged.isKey }
            if survivor.updatedAt != merged.updatedAt { survivor.updatedAt = merged.updatedAt }
        }
        for redundant in plan.redundant {
            context.delete(redundant)
        }
        return plan.redundant.count
    }
}

// MARK: - Deduplicable conformances
//
// Dedup is defined on `dedupeKey`, never on object identity and never on the SwiftData
// persistent ID. `recordID` here is the record's own stored UUID, which is stable across
// devices; the persistent ID is not.

extension EventRecord: Deduplicable {
    var recordID: UUID { eventID }
}

extension WorksheetRecord: Deduplicable {
    var recordID: UUID { worksheetID }
}

extension WorksheetQuestionRecord: Deduplicable {
    var recordID: UUID { questionID }
}

extension PackRecord: Deduplicable {
    /// Packs have no natural UUID; the dedupe key is `(identifier, version)`, and a stable
    /// UUID is derived from it so the tiebreak is deterministic across devices.
    var recordID: UUID { UUID.derived(from: dedupeKey) }
}

extension PackProblemRecord: Deduplicable {
    var recordID: UUID { UUID.derived(from: dedupeKey) }
}

extension KeyProblemRecord: Deduplicable {
    /// No natural UUID — a key problem is naturally identified by `problemID`, so flagging
    /// the same problem on two devices before they sync collapses to one record.
    var recordID: UUID { UUID.derived(from: dedupeKey) }

    /// The user-editable fields, as the pure merge sees them.
    var annotation: KeyAnnotation {
        KeyAnnotation(note: note, isKey: isKey, updatedAt: updatedAt)
    }
}

extension UUID {
    /// A deterministic UUID from a string, so records without their own identifier still
    /// get an order-independent tiebreak. FNV-1a, seeded twice for 128 bits.
    static func derived(from text: String) -> UUID {
        var high: UInt64 = 0xCBF2_9CE4_8422_2325
        var low: UInt64 = 0x9E37_79B9_7F4A_7C15
        for byte in text.utf8 {
            high = (high ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
            low = (low ^ UInt64(byte &+ 1)) &* 0x0000_0100_0000_01B3
        }
        let bytes = withUnsafeBytes(of: high.bigEndian, Array.init)
            + withUnsafeBytes(of: low.bigEndian, Array.init)
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
