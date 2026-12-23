//  MacSessionExporter.swift
//  The only `SessionExporting` conformance in the app. macOS target only — this file is
//  excluded from the iOS target's sources in `project.yml`, so it does not compile there.

import Foundation
import MathPracticeCore

struct MacSessionExporter: SessionExporting {
    @MainActor
    func pdf(
        session: PracticeSession,
        registry: TopicRegistry,
        detail: SessionExportDetail,
        resolve: (SessionEntry) -> GeneratedProblem?
    ) async throws -> Data {
        let document = MathDocument.session(session, registry: registry, detail: detail, resolve: resolve)
        return try await MathRenderer().pdfData(for: document)
    }
}
