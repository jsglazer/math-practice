//  EventStore.swift
//  Appending to, and reading back, the one synced write surface.
//
//  Everything the app records — attempts, worksheet self-reports, manual level overrides,
//  ladder-threshold changes — goes through `append`. Nothing else writes to the Log store,
//  and nothing anywhere mutates or deletes an event once it is in.

import Foundation
import MathPracticeCore
import SwiftData

@MainActor
final class EventStore {
    private let context: ModelContext
    private let deviceID: DeviceID
    private let clock: () -> Date
    private let save: ContextSave

    init(
        context: ModelContext,
        deviceID: DeviceID,
        clock: @escaping () -> Date = Date.init,
        save: @escaping ContextSave = ContextSaving.live
    ) {
        self.context = context
        self.deviceID = deviceID
        self.clock = clock
        self.save = save
    }

    /// Every event in the store, as the pure values core folds over.
    func allEvents() throws -> [PracticeEvent] {
        let descriptor = FetchDescriptor<EventRecord>(sortBy: [SortDescriptor(\.createdAt)])
        return try context.fetchOrThrow(descriptor).compactMap(\.practiceEvent)
    }

    /// How many events in the store were written under `identifier`. Feeds the
    /// `DeviceIdentityPolicy` check at launch.
    static func eventCount(in context: ModelContext, deviceIdentifier identifier: String) throws -> Int {
        let descriptor = FetchDescriptor<EventRecord>(predicate: #Predicate { $0.deviceIdentifier == identifier })
        do {
            return try context.fetchCount(descriptor)
        } catch {
            throw PersistenceError.fetchFailed(error.localizedDescription)
        }
    }

    /// The next monotonic ordinal for this device.
    ///
    /// Derived from the store rather than kept in UserDefaults: local counter state that can
    /// drift from the store is exactly how two events end up sharing an identity. A failed
    /// fetch throws rather than answering 0: a reused ordinal is a dedupe-key collision, and
    /// the dedup pass would delete one of two genuine events.
    func nextOrdinal() throws -> Int {
        let identifier = deviceID.rawValue
        var descriptor = FetchDescriptor<EventRecord>(
            predicate: #Predicate { $0.deviceIdentifier == identifier },
            sortBy: [SortDescriptor(\.ordinal, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let highest = try context.fetchOrThrow(descriptor).first?.ordinal ?? -1
        return highest + 1
    }

    /// Appends one event. Returns the event that was written.
    @discardableResult
    func append(
        kind: PracticeEventKind,
        key: PracticeKey?,
        difficulty: Int?,
        templateID: TemplateID?,
        problemID: String? = nil,
        seed: UInt64? = nil
    ) throws -> PracticeEvent {
        let event = PracticeEvent(
            id: UUID(),
            createdAt: clock(),
            deviceID: deviceID,
            ordinal: try nextOrdinal(),
            key: key,
            difficulty: difficulty,
            templateID: templateID,
            problemID: problemID,
            seed: seed,
            kind: kind
        )
        try append(event)
        return event
    }

    /// Appends pre-built events — the worksheet self-report path builds a batch in core.
    /// All or nothing: if the save fails, none of the batch stays in the context.
    func append(_ events: [PracticeEvent]) throws {
        for event in events {
            context.insert(EventRecord(event: event))
        }
        try context.commit(using: save)
    }

    func append(_ event: PracticeEvent) throws {
        try append([event])
    }

    // MARK: - Convenience writers

    func recordAttempt(_ outcome: AttemptOutcome, problem: GeneratedProblem) throws {
        try append(
            kind: .attempt(outcome),
            key: problem.practiceKey,
            difficulty: problem.difficulty,
            templateID: problem.templateID,
            problemID: problem.problemID,
            seed: problem.seed
        )
    }

    /// Records a skip, with an optional note the user typed for later review.
    func recordSkip(problem: GeneratedProblem, note: String?) throws {
        try append(
            kind: .skipped(note: note),
            key: problem.practiceKey,
            difficulty: problem.difficulty,
            templateID: problem.templateID,
            problemID: problem.problemID,
            seed: problem.seed
        )
    }

    func recordLadderConfiguration(_ configuration: LadderConfiguration) throws {
        try append(kind: .ladderConfiguration(configuration), key: nil, difficulty: nil, templateID: nil)
    }

    func recordManualLevel(_ level: Int, for key: PracticeKey) throws {
        try append(kind: .manualLevelOverride(level: level), key: key, difficulty: nil, templateID: nil)
    }

    /// Appends a whole worksheet self-report session in one batch, numbering the ordinals
    /// consecutively so each event keeps a distinct identity.
    func recordWorksheetSelfReport(worksheet: Worksheet, outcomes: [Int: AttemptOutcome]) throws {
        let first = try nextOrdinal()
        let identifiers = (0..<outcomes.count).map { _ in UUID() }
        let events = WorksheetBuilder.selfReportEvents(
            worksheet: worksheet,
            outcomes: outcomes,
            stamping: EventStamping(
                deviceID: deviceID,
                firstOrdinal: first,
                timestamp: clock(),
                identifiers: identifiers
            )
        )
        try append(events)
    }
}
