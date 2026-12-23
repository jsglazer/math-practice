//  PDFExport.swift
//  A finished PDF on its way to the save panel, shared by the Key, session and worksheet
//  exports.
//
//  The bytes exist before the panel opens. The exports used to save an empty placeholder and
//  overwrite it once the page had rendered, so every failure or hang in between left the
//  user a 0-byte "corrupt" file. Now a failed render shows an error and saves nothing.

import SwiftUI
import UniformTypeIdentifiers

/// A rendered PDF and the filename to suggest for it.
struct PDFExport: Equatable, Sendable {
    let id = UUID()
    let data: Data
    let filename: String
}

private struct PDFFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct PDFExportModifier: ViewModifier {
    let export: PDFExport?
    let onFailure: (any Error) -> Void

    /// Separate from `export`, so dismissing the panel cannot take the document away while
    /// it is being written.
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: export) { _, new in isPresented = new != nil }
            .fileExporter(
                isPresented: $isPresented,
                document: export.map { PDFFile(data: $0.data) },
                contentType: .pdf,
                defaultFilename: export?.filename
            ) { result in
                if case let .failure(error) = result { onFailure(error) }
            }
    }
}

extension View {
    /// Opens the save panel each time `export` is set to a new PDF.
    func savesPDF(_ export: PDFExport?, onFailure: @escaping (any Error) -> Void) -> some View {
        modifier(PDFExportModifier(export: export, onFailure: onFailure))
    }
}
