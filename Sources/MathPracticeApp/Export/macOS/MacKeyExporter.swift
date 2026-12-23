//  MacKeyExporter.swift
//  The only `KeyExporting` conformance in the app. macOS target only — this file is
//  excluded from the iOS target's sources in `project.yml`, so it does not compile there.

import Foundation
import MathPracticeCore

struct MacKeyExporter: KeyExporting {
    @MainActor
    func pdf(keyProblems: [KeyProblemRecord], registry: TopicRegistry) async throws -> Data {
        let document = MathDocument.keyProblems(keyProblems, registry: registry)
        return try await MathRenderer().pdfData(for: document)
    }
}
