//  TestSupport.swift
//  Shared fixtures for the app-shell tests: an in-memory two-store container, a save that
//  fails on demand, and deterministic problems and packs.

import Foundation
import MathPracticeCore
import SwiftData

struct InjectedSaveFailure: Error, LocalizedError {
    var errorDescription: String? { "injected save failure" }
}

/// A save that can be switched to fail, standing in for a full disk or a store fault.
@MainActor
final class SwitchableSave {
    var fails = false

    var action: ContextSave {
        { [unowned self] context in
            if self.fails { throw InjectedSaveFailure() }
            try context.save()
        }
    }
}

@MainActor
enum Fixtures {
    /// A fresh in-memory container with both stores — no disk, no CloudKit.
    static func context() throws -> ModelContext {
        let container = try Persistence.makeContainer(inMemory: true)
        containers.append(container)
        return ModelContext(container)
    }

    /// Keeps containers alive for the test process — a context does not retain its container.
    private static var containers: [ModelContainer] = []

    static let registry = TopicRegistry.standard

    /// A deterministic template-generated problem.
    static func problem(seed: UInt64 = 7) throws -> GeneratedProblem {
        var generator = RandomSource(seed: seed)
        let request = PracticeRequest(topic: .derivatives, subType: .powerRule, difficulty: .fixed(3))
        return try ProblemSelector(registry: registry)
            .next(request, ladder: DifficultyLadder.fold([]), using: &generator)
    }

    static func packProblem(index: Int, difficulty: Int = 5) -> PackProblem {
        PackProblem(
            index: index,
            subTypeID: .chainRule,
            difficulty: difficulty,
            instruction: "Differentiate with respect to x",
            promptLatex: "\\sin\\left(x^{\\(index + 2)}\\right)",
            answerLatex: "\\(index + 2) x^{\\(index + 1)} \\cos\\left(x^{\\(index + 2)}\\right)",
            steps: [.narrative("Apply the chain rule", latex: "f'(g)g'")],
            canonicalPrompt: "sin((x)**(\\(index + 2)))",
            canonicalAnswer: "(\\(index + 2)*x**\\(index + 1)*cos((x)**(\\(index + 2))))"
        )
    }

    static func pack(identifier: String = "llm-chain", version: Int = 1, count: Int = 3) -> ProblemPack {
        ProblemPack(
            identifier: identifier,
            version: version,
            title: "Chain rule, LLM authored",
            topicID: .derivatives,
            problems: (0..<count).map { packProblem(index: $0) }
        )
    }

    /// Writes `pack` to a temporary JSON file and returns its URL.
    static func packFile(_ pack: ProblemPack) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pack-\(UUID().uuidString).json")
        try JSONEncoder().encode(pack).write(to: url)
        return url
    }
}
