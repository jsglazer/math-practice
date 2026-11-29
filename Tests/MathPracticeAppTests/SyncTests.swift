//  SyncTests.swift
//  The dedup pass and what AppModel does around it (Update011, audit findings 2, 3, 5, 6, 9).

import Foundation
import MathPracticeCore
import SwiftData
import Testing

/// Two copies of one Key problem, as two devices annotating it offline would leave them.
@MainActor
func insertDuplicateKeyRecords(for problem: GeneratedProblem, into context: ModelContext) {
    context.insert(KeyProblemRecord(problem: problem, note: "a", createdAt: Date(timeIntervalSinceReferenceDate: 1)))
    context.insert(KeyProblemRecord(problem: problem, note: "b", createdAt: Date(timeIntervalSinceReferenceDate: 2)))
}

@MainActor
@Suite("Dedup pass")
struct DeduplicationServiceTests {
    @Test("Two devices' annotations on one Key problem merge into the survivor")
    func keyProblemCopiesMerge() throws {
        let context = try Fixtures.context()
        let problem = try Fixtures.problem()
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let fromA = KeyProblemRecord(problem: problem, note: "from A", createdAt: base, isKey: false)
        let later = base.addingTimeInterval(30)
        let fromB = KeyProblemRecord(problem: problem, note: "from B", createdAt: later, isKey: true)
        fromB.updatedAt = later
        context.insert(fromA)
        context.insert(fromB)
        try context.save()

        let service = DeduplicationService(context: context)
        #expect(try service.runPass() == 1)

        let records = try context.fetch(FetchDescriptor<KeyProblemRecord>())
        #expect(records.count == 1)
        #expect(records.first?.isKey == true)
        #expect(records.first?.note == "from A\n\nfrom B")
        #expect(try service.runPass() == 0)
    }

    @Test("Duplicate packs are actually removed — their shared derived recordID no longer hides them")
    func duplicatePacksAreRemoved() throws {
        let context = try Fixtures.context()
        let validated = try PackValidator.validate(Fixtures.pack(), registry: Fixtures.registry).get()
        for offset in 0..<2 {
            let importedAt = Date(timeIntervalSinceReferenceDate: Double(offset))
            context.insert(PackRecord(pack: validated.pack, importedAt: importedAt))
        }
        try context.save()

        let service = DeduplicationService(context: context)
        #expect(try service.runPass() == 1)
        #expect(try context.fetch(FetchDescriptor<PackRecord>()).count == 1)
    }

    @Test("A failed save rolls the pass back and is reported, not swallowed")
    func failedPassIsReported() throws {
        let context = try Fixtures.context()
        let problem = try Fixtures.problem()
        insertDuplicateKeyRecords(for: problem, into: context)
        try context.save()

        let saver = SwitchableSave()
        saver.fails = true
        let service = DeduplicationService(context: context, save: saver.action)
        #expect(service.runPassReportingErrors() == 0)
        #expect(service.lastPassError != nil)
        #expect(try context.fetch(FetchDescriptor<KeyProblemRecord>()).count == 2)
    }
}

@MainActor
@Suite("AppModel")
struct AppModelTests {
    func makeModel(context: ModelContext, save: @escaping ContextSave = ContextSaving.live) -> AppModel {
        AppModel(context: context, deviceID: DeviceID("device-a"), sessionSeed: 11, save: save)
    }

    @Test("A remote change reloads the model, so synced records appear without a local action")
    func remoteChangeReloads() throws {
        let context = try Fixtures.context()
        let model = makeModel(context: context)
        model.reload()
        #expect(model.events.isEmpty)

        // Another device's attempt arriving through CloudKit.
        let otherDevice = EventStore(context: context, deviceID: DeviceID("device-b"))
        try otherDevice.recordAttempt(.correct, problem: try Fixtures.problem())
        #expect(model.events.isEmpty)

        model.deduplication.handleRemoteChange()
        #expect(model.events.count == 1)
        #expect(model.sessions.count == 1)
    }

    @Test("A dedup pass that deleted Key records leaves no dangling models in the cache")
    func passDeletingRecordsReloads() throws {
        let context = try Fixtures.context()
        let problem = try Fixtures.problem()
        insertDuplicateKeyRecords(for: problem, into: context)
        try context.save()

        let model = makeModel(context: context)
        model.reload()
        #expect(model.keyProblems.count == 2)
        model.deduplication.handleRemoteChange()
        #expect(model.keyProblems.count == 1)
        #expect(model.keyNote(for: problem.problemID) == "a\n\nb")
    }

    @Test("A failed save keeps the problem on screen and reports the error")
    func failedRecordIsSurfaced() throws {
        let context = try Fixtures.context()
        let saver = SwitchableSave()
        let model = makeModel(context: context, save: saver.action)
        model.reload()
        model.nextProblem()
        let posed = model.currentProblem

        saver.fails = true
        model.record(.correct)
        #expect(model.lastError != nil)
        #expect(model.currentProblem == posed)
        #expect(model.events.isEmpty)

        saver.fails = false
        model.record(.correct)
        #expect(model.events.count == 1)
        #expect(model.lastError == nil)
    }

    @Test("Imported packs are served by practice once installed")
    func importedPacksReachPractice() throws {
        let context = try Fixtures.context()
        let model = makeModel(context: context)
        _ = try model.packImportService.install(Fixtures.pack())
        model.reload()
        #expect(model.packProblems.count == 3)

        model.selectedTopic = .derivatives
        model.selectedSubType = .chainRule
        model.useAdaptiveDifficulty = false
        model.chosenDifficulty = 5
        let packIDs = Set(model.packProblems.map(\.problemID))
        var served = false
        for _ in 0..<200 {
            model.nextProblem()
            if let id = model.currentProblem?.problemID, packIDs.contains(id) {
                served = true
                break
            }
        }
        #expect(served)
    }

    @Test("Sessions and the dashboard are folded on reload, not on every access")
    func derivedViewsAreCached() throws {
        let context = try Fixtures.context()
        let model = makeModel(context: context)
        model.reload()
        model.nextProblem()
        model.record(.correct)
        #expect(model.sessions.count == 1)

        // A write that bypasses the model is not seen until the next reload.
        try EventStore(context: context, deviceID: DeviceID("device-b"))
            .recordAttempt(.incorrect, problem: try Fixtures.problem(seed: 99))
        #expect(model.sessions.first?.attempts == 1)
        model.reload()
        #expect(model.events.count == 2)
    }
}

@MainActor
@Suite("Device identity")
struct DeviceIdentityTests {
    func scratchDefaults() throws -> UserDefaults {
        let name = "MathPracticeAppTests.\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    @Test("A healthy identifier is stable across launches")
    func stableAcrossLaunches() throws {
        let defaults = try scratchDefaults()
        let first = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 0 }
        let second = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 5 }
        #expect(first == second)
    }

    @Test("Preferences restored onto new hardware get a fresh identifier")
    func restoreRemints() throws {
        let defaults = try scratchDefaults()
        let original = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 0 }
        let restored = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-2") { _ in 40 }
        #expect(restored != original)
        // And the new identifier is then stable on the new hardware.
        #expect(DeviceIdentity.current(defaults: defaults, fingerprint: "hw-2") { _ in 1 } == restored)
    }

    @Test("A reset store re-mints so ordinals cannot restart under the old identifier")
    func resetStoreRemints() throws {
        let defaults = try scratchDefaults()
        let original = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 0 }
        #expect(DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 0 } != original)
    }

    @Test("An unreadable store keeps the identifier rather than guessing")
    func unreadableStoreKeeps() throws {
        let defaults = try scratchDefaults()
        let original = DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in 3 }
        #expect(DeviceIdentity.current(defaults: defaults, fingerprint: "hw-1") { _ in nil } == original)
    }
}
