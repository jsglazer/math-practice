//  MacWorksheetExporter.swift
//  The only `WorksheetExporting` conformance in the app. macOS target only — this file is
//  excluded from the iOS target's sources in `project.yml`, so it does not compile there.

import Foundation
import MathPracticeCore

struct MacWorksheetExporter: WorksheetExporting {
    @MainActor
    func pdf(worksheet: Worksheet) async throws -> Data {
        // `pdfData(for:)` awaits the KaTeX completion signal and re-checks the rendered
        // state before it will call through to createPDF — see MathRenderer.
        return try await MathRenderer().pdfData(for: .worksheet(worksheet))
    }
}
