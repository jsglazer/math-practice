//  PDFExportTests.swift
//  End-to-end PDF export (Update013): the real page, the real KaTeX, the real bytes. The
//  render gate used to be tested only with hand-fed completion messages, so nothing noticed
//  that an off-screen page never sent one.

import Foundation
import MathPracticeCore
import PDFKit
import Testing

@MainActor
@Suite("PDF export", .serialized)
struct PDFExportTests {
    let bundle = Bundle(for: SwitchableSave.self)

    @Test("An off-screen document exports a one-page Letter PDF with its text on it", .timeLimit(.minutes(1)))
    func exportsText() async throws {
        let document = MathDocument(
            title: "Key Problems",
            subtitle: "1 problem",
            blocks: [
                MathBlock(latex: "\\frac{d}{dx} x^{2}", label: "1. Derivatives"),
                MathBlock(latex: MathDocument.latexText("watch the 50% & $ sign"), style: .inline, label: "Note")
            ]
        )
        let pdf = try await export(document)
        #expect(pdf.pageCount == 1)
        #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == MathRenderer.letterSize)
        let text = try #require(pdf.string)
        #expect(text.contains("Key Problems"))
        #expect(text.contains("Derivatives"))
        #expect(text.contains("50%"))
    }

    @Test("A long document runs onto further pages, every problem printed exactly once", .timeLimit(.minutes(1)))
    func exportsEveryPage() async throws {
        let blocks = (1...40).map { MathBlock(latex: "\\frac{x^{2}}{y}", label: "Problem-\($0).") }
        let pdf = try await export(MathDocument(title: "Key Problems", blocks: blocks))
        #expect(pdf.pageCount > 1)
        let text = try #require(pdf.string)
        for number in 1...40 {
            #expect(text.components(separatedBy: "Problem-\(number).").count == 2, "problem \(number)")
        }
        let last = try #require(pdf.page(at: pdf.pageCount - 1)?.string)
        #expect(last.contains("Problem-40."))
    }

    private func export(_ document: MathDocument) async throws -> PDFDocument {
        let data = try await MathRenderer(bundle: bundle).pdfData(for: document)
        if let directory = ProcessInfo.processInfo.environment["PDF_EXPORT_DIR"] {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(document.blocks.count)-blocks.pdf")
            try data.write(to: url)
        }
        return try #require(PDFDocument(data: data))
    }
}
