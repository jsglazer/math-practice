//  StoreTests.swift
//  The SwiftData stores against an in-memory container: failed saves are reported and
//  rolled back instead of swallowed (Update011, audit finding 4).

import Foundation
import MathPracticeCore
import SwiftData
import Testing

@MainActor
@Suite("SwiftData stores")
struct StoreTests {
    @Test("Events round-trip and ordinals increase per device")
    func eventsRoundTrip() throws {
        let context = try Fixtures.context()
        let store = EventStore(context: context, deviceID: DeviceID("device-a"))
        let problem = try Fixtures.problem()
        try store.recordAttempt(.correct, problem: problem)
        try store.recordSkip(problem: problem, note: "later")
        let events = try store.allEvents()
        #expect(events.count == 2)
        #expect(events.map(\.ordinal).sorted() == [0, 1])
        #expect(try store.nextOrdinal() == 2)
    }

    @Test("A failed save throws and leaves no half-written attempt behind")
    func failedEventSaveIsReportedAndRolledBack() throws {
        let context = try Fixtures.context()
        let saver = SwitchableSave()
        let store = EventStore(context: context, deviceID: DeviceID("device-a"), save: saver.action)
        let problem = try Fixtures.problem()

        saver.fails = true
        #expect(throws: PersistenceError.self) { try store.recordAttempt(.correct, problem: problem) }
        #expect(try store.allEvents().isEmpty)

        // The rolled-back insert must not sneak in with the next successful save.
        saver.fails = false
        try store.recordAttempt(.incorrect, problem: problem)
        let events = try store.allEvents()
        #expect(events.count == 1)
        #expect(events.first?.kind == .attempt(.incorrect))
        #expect(events.first?.ordinal == 0)
    }

    @Test("A failed Key-star save throws and the problem stays unstarred")
    func failedKeySaveIsReported() throws {
        let context = try Fixtures.context()
        let saver = SwitchableSave()
        let store = KeyProblemStore(context: context, save: saver.action)
        let problem = try Fixtures.problem()

        saver.fails = true
        #expect(throws: PersistenceError.self) { try store.flag(problem) }
        #expect(try store.isFlagged(problem.problemID) == false)
        #expect(try store.allRecords().isEmpty)
    }

    @Test("A failed worksheet save throws and nothing is stored")
    func failedWorksheetSaveIsReported() throws {
        let context = try Fixtures.context()
        let saver = SwitchableSave()
        let store = WorksheetStore(context: context, save: saver.action)
        saver.fails = true
        #expect(throws: PersistenceError.self) {
            try store.persist(name: "Sheet", problems: [try Fixtures.problem()])
        }
        #expect(try store.all().isEmpty)
    }

    @Test("Events written under an identifier are counted for the identity check")
    func eventCountPerIdentifier() throws {
        let context = try Fixtures.context()
        let store = EventStore(context: context, deviceID: DeviceID("device-a"))
        try store.recordAttempt(.correct, problem: try Fixtures.problem())
        #expect(try EventStore.eventCount(in: context, deviceIdentifier: "device-a") == 1)
        #expect(try EventStore.eventCount(in: context, deviceIdentifier: "device-b") == 0)
    }
}

@MainActor
@Suite("Pack import")
struct PackImportServiceTests {
    @Test("Importing a pack file stores its problems as visible")
    func importStoresVisibleProblems() async throws {
        let context = try Fixtures.context()
        let service = PackImportService(context: context, registry: Fixtures.registry)
        let result = try await service.importPack(at: try Fixtures.packFile(Fixtures.pack()))
        #expect(result == .installed(identifier: "llm-chain", version: 1, problems: 3))
        #expect(try service.visibleProblems().count == 3)
    }

    @Test("A failed save reports failure and rolls back the hiding of the older version")
    func failedSupersedeRollsBack() throws {
        let context = try Fixtures.context()
        let saver = SwitchableSave()
        let service = PackImportService(context: context, registry: Fixtures.registry, save: saver.action)
        _ = try service.install(Fixtures.pack(version: 1))

        saver.fails = true
        #expect(throws: PackImportError.self) { try service.install(Fixtures.pack(version: 2)) }

        let packs = try context.fetch(FetchDescriptor<PackRecord>())
        #expect(packs.count == 1)
        #expect(packs.first?.version == 1)
        #expect(packs.first?.isHidden == false)
        #expect(try service.visibleProblems().count == 3)
    }

    @Test("A pack file over the size limit is refused before it is read")
    func oversizedFileIsRefused() async throws {
        let url = try Fixtures.packFile(Fixtures.pack(count: 5))
        await #expect(throws: PackImportError.self) {
            _ = try await PackImportService.readPack(at: url, limit: 64)
        }
    }

    @Test("A file that is not a pack is reported as malformed")
    func malformedFileIsReported() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bad-\(UUID().uuidString).json")
        try Data("{ not json".utf8).write(to: url)
        do {
            _ = try await PackImportService.readPack(at: url)
            Issue.record("expected a malformed-pack error")
        } catch let error as PackImportError {
            guard case .malformed = error else {
                Issue.record("expected .malformed, got \(error)")
                return
            }
        }
    }

    @Test("Hidden versions stay resolvable for session history")
    func hiddenVersionsStayResolvable() throws {
        let context = try Fixtures.context()
        let service = PackImportService(context: context, registry: Fixtures.registry)
        _ = try service.install(Fixtures.pack(version: 1))
        _ = try service.install(Fixtures.pack(version: 2))
        #expect(try service.visibleProblems().count == 3)
        #expect(try service.problems(includingHidden: true).count == 6)
    }
}
