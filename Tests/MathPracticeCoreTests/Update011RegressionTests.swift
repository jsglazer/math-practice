//  Update011RegressionTests.swift
//  Regression tests for the Update011 fixes that live in the pure core: imported pack
//  problems reaching the selector, Key-problem annotations surviving dedup, and the device
//  identifier being re-minted when it can no longer be trusted to be unique.

import Foundation
import Testing
@testable import MathPracticeCore

@Suite("Pack problems in selection")
struct PackSelectionTests {
    let registry = TopicRegistry.standard

    /// A validated three-problem chain-rule pack at level 5, as the import would store it.
    func packProblems(difficulty: Int = 5, subType: SubTypeID = .chainRule) throws -> [GeneratedProblem] {
        let tests = PackImportTests()
        let pack = tests.makePack(problems: (0..<3).map {
            tests.makeProblem(index: $0, difficulty: difficulty, subType: subType)
        })
        return try PackValidator.validate(pack, registry: registry).get().problems()
    }

    func draw(
        _ selector: ProblemSelector,
        _ request: PracticeRequest,
        count: Int = 200,
        seed: UInt64 = 42
    ) throws -> [GeneratedProblem] {
        var generator = RandomSource(seed: seed)
        let ladder = DifficultyLadder.fold([])
        return try (0..<count).map { _ in try selector.next(request, ladder: ladder, using: &generator) }
    }

    @Test("Imported pack problems are served when topic, sub-type and level match")
    func packProblemsAreServed() throws {
        let pack = try packProblems()
        let selector = ProblemSelector(registry: registry, packProblems: pack)
        let request = PracticeRequest(topic: .derivatives, subType: .chainRule, difficulty: .fixed(5))
        let drawn = try draw(selector, request)
        let packIDs = Set(pack.map(\.problemID))
        #expect(drawn.contains { packIDs.contains($0.problemID) })
        // Templates still take part — packs join the pool rather than replacing it.
        #expect(drawn.contains { !packIDs.contains($0.problemID) })
    }

    @Test("Pack problems respect the difficulty filter")
    func packProblemsRespectDifficulty() throws {
        let pack = try packProblems(difficulty: 5)
        let selector = ProblemSelector(registry: registry, packProblems: pack)
        let request = PracticeRequest(topic: .derivatives, subType: .chainRule, difficulty: .fixed(4))
        let packIDs = Set(pack.map(\.problemID))
        #expect(try draw(selector, request).allSatisfy { !packIDs.contains($0.problemID) })
    }

    @Test("Pack problems respect the sub-type filter")
    func packProblemsRespectSubType() throws {
        let pack = try packProblems(subType: .chainRule)
        let selector = ProblemSelector(registry: registry, packProblems: pack)
        let request = PracticeRequest(topic: .derivatives, subType: .powerRule, difficulty: .fixed(5))
        let packIDs = Set(pack.map(\.problemID))
        #expect(try draw(selector, request).allSatisfy { !packIDs.contains($0.problemID) })
    }

    @Test("A random-mix request can draw a pack problem, and it always matches its key")
    func randomMixServesMatchingPackProblems() throws {
        let pack = try packProblems()
        let selector = ProblemSelector(registry: registry, packProblems: pack)
        let request = PracticeRequest(topic: nil, subType: nil, difficulty: .fixed(5))
        let packIDs = Set(pack.map(\.problemID))
        let served = try draw(selector, request, count: 600).filter { packIDs.contains($0.problemID) }
        #expect(!served.isEmpty)
        #expect(served.allSatisfy { $0.subTypeID == .chainRule && $0.difficulty == 5 })
    }

    @Test("With no packs installed the seeded sequence is unchanged")
    func noPacksKeepsTheSeededSequence() throws {
        let request = PracticeRequest(topic: nil, subType: nil, difficulty: .adaptive)
        let before = try draw(ProblemSelector(registry: registry), request, count: 50)
        let after = try draw(ProblemSelector(registry: registry, packProblems: []), request, count: 50)
        #expect(before.map(\.problemID) == after.map(\.problemID))
    }
}

@Suite("Key-problem annotation merge")
struct KeyAnnotationMergeTests {
    let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("A star on either copy survives the merge")
    func starSurvives() {
        let merged = KeyAnnotationMerge.merge([
            KeyAnnotation(note: "", isKey: false, updatedAt: base),
            KeyAnnotation(note: "", isKey: true, updatedAt: base.addingTimeInterval(5))
        ])
        #expect(merged.isKey)
    }

    @Test("Notes from both devices are both kept, oldest edit first")
    func notesFromBothCopiesAreKept() {
        let merged = KeyAnnotationMerge.merge([
            KeyAnnotation(note: "second thought", isKey: true, updatedAt: base.addingTimeInterval(10)),
            KeyAnnotation(note: "first thought", isKey: false, updatedAt: base)
        ])
        #expect(merged.note == "first thought\n\nsecond thought")
        #expect(merged.updatedAt == base.addingTimeInterval(10))
    }

    @Test("The merge is order-independent and idempotent")
    func orderIndependentAndIdempotent() {
        let copies = [
            KeyAnnotation(note: "a", isKey: false, updatedAt: base),
            KeyAnnotation(note: "b", isKey: true, updatedAt: base.addingTimeInterval(1)),
            KeyAnnotation(note: "a", isKey: false, updatedAt: base.addingTimeInterval(2))
        ]
        let forward = KeyAnnotationMerge.merge(copies)
        #expect(forward == KeyAnnotationMerge.merge(copies.reversed()))
        #expect(forward.note == "a\n\nb")
        #expect(KeyAnnotationMerge.merge([forward]) == forward)
    }

    @Test("Empty notes add nothing")
    func emptyNotesAreIgnored() {
        let merged = KeyAnnotationMerge.merge([
            KeyAnnotation(note: "keep me", isKey: true, updatedAt: base),
            KeyAnnotation(note: "  ", isKey: true, updatedAt: base.addingTimeInterval(1))
        ])
        #expect(merged.note == "keep me")
    }
}

@Suite("Device identity policy")
struct DeviceIdentityPolicyTests {
    @Test("A first launch mints an identifier")
    func firstLaunchMints() {
        let reason = DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: nil, storedFingerprint: nil, currentFingerprint: "hw-1", localEventCount: 0
        )
        #expect(reason == .noStoredIdentifier)
    }

    @Test("An identifier restored onto different hardware is re-minted")
    func restoredOntoNewHardwareRemints() {
        let reason = DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: "id", storedFingerprint: "hw-old", currentFingerprint: "hw-new", localEventCount: 40
        )
        #expect(reason == .hardwareChanged)
    }

    @Test("A reset store with surviving preferences re-mints instead of restarting ordinals at 0")
    func resetStoreRemints() {
        let reason = DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: "id", storedFingerprint: "hw-1", currentFingerprint: "hw-1", localEventCount: 0
        )
        #expect(reason == .noLocalEvents)
    }

    @Test("A healthy identifier is kept, including one minted before fingerprints existed")
    func healthyIdentifierIsKept() {
        #expect(DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: "id", storedFingerprint: "hw-1", currentFingerprint: "hw-1", localEventCount: 3
        ) == nil)
        #expect(DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: "id", storedFingerprint: nil, currentFingerprint: "hw-1", localEventCount: 3
        ) == nil)
    }
}
