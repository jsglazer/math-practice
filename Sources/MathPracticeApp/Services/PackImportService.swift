//  PackImportService.swift
//  Importing LLM-authored problem packs from a file.
//
//  A pack is validated wholesale and rejected in full on any single failure — it is never
//  partially imported. Re-importing the same `(identifier, version)` is a no-op; a higher
//  version supersedes and HIDES the earlier one without deleting it, because the append-only
//  attempt log references problems from that earlier version.

import Foundation
import MathPracticeCore
import SwiftData

/// What an import did, for the UI to report.
enum PackImportResult: Equatable {
    case installed(identifier: String, version: Int, problems: Int)
    case superseded(identifier: String, version: Int, problems: Int, hidden: [Int])
    case alreadyInstalled(identifier: String, version: Int)
    case refusedOlderVersion(identifier: String, installedVersion: Int)
}

enum PackImportError: Error, LocalizedError, Equatable {
    case unreadable(underlying: String)
    case tooLarge(bytes: Int, limit: Int)
    case malformed(underlying: String)
    case invalid(PackValidationFailure)
    case saveFailed(underlying: String)

    var errorDescription: String? {
        switch self {
        case let .unreadable(underlying): return "Could not read the pack file: \(underlying)"
        case let .tooLarge(bytes, limit):
            let formatter = ByteCountFormatter()
            return "The pack file is \(formatter.string(fromByteCount: Int64(bytes))); "
                + "packs are limited to \(formatter.string(fromByteCount: Int64(limit)))."
        case let .saveFailed(underlying): return "The pack was not imported — saving it failed: \(underlying)"
        case let .malformed(underlying): return "The pack file is not valid JSON: \(underlying)"
        case let .invalid(failure): return "The pack was rejected: \(failure.description)"
        }
    }
}

@MainActor
final class PackImportService {
    /// The largest pack file the import will read. A 500-problem pack with full worked
    /// steps is well under 1 MB; anything near this is not a pack.
    nonisolated static let maximumFileSize = 8 * 1024 * 1024

    private let context: ModelContext
    private let registry: TopicRegistry
    private let clock: () -> Date
    private let save: ContextSave

    init(
        context: ModelContext,
        registry: TopicRegistry,
        clock: @escaping () -> Date = Date.init,
        save: @escaping ContextSave = ContextSaving.live
    ) {
        self.context = context
        self.registry = registry
        self.clock = clock
        self.save = save
    }

    /// Reads, validates and imports a pack file. The file read and JSON decode run off the
    /// main actor, so a large file cannot freeze the UI; only the store write runs here.
    func importPack(at url: URL) async throws -> PackImportResult {
        let pack = try await Self.readPack(at: url)
        return try install(pack)
    }

    /// Reads and decodes a pack file on a background executor, refusing anything larger
    /// than `limit` before reading it into memory.
    nonisolated static func readPack(at url: URL, limit: Int = maximumFileSize) async throws -> ProblemPack {
        try await Task.detached(priority: .userInitiated) {
            let needsScope = url.startAccessingSecurityScopedResource()
            defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limit {
                throw PackImportError.tooLarge(bytes: size, limit: limit)
            }
            let data: Data
            do {
                data = try Data(contentsOf: url, options: .mappedIfSafe)
            } catch {
                throw PackImportError.unreadable(underlying: error.localizedDescription)
            }
            // Re-checked on the bytes actually read, in case the size attribute was absent.
            guard data.count <= limit else { throw PackImportError.tooLarge(bytes: data.count, limit: limit) }

            do {
                return try JSONDecoder().decode(ProblemPack.self, from: data)
            } catch {
                throw PackImportError.malformed(underlying: error.localizedDescription)
            }
        }.value
    }

    /// The store-touching half. Validation and the decision both happen before this writes.
    func install(_ pack: ProblemPack) throws -> PackImportResult {
        let validated: ValidatedPack
        switch PackValidator.validate(pack, registry: registry) {
        case let .success(result):
            validated = result
        case let .failure(failure):
            throw PackImportError.invalid(failure)
        }

        let existing = try context.fetchOrThrow(FetchDescriptor<PackRecord>())
        let decision = PackImportPlanner.plan(
            candidate: pack,
            installed: existing.map(\.installed)
        )

        switch decision {
        case let .noOp(identifier, version):
            return .alreadyInstalled(identifier: identifier, version: version)

        case let .supersededByNewer(installedVersion):
            return .refusedOlderVersion(identifier: pack.identifier, installedVersion: installedVersion)

        case .install:
            let count = try write(validated)
            return .installed(identifier: pack.identifier, version: pack.version, problems: count)

        case let .supersede(hiding):
            for record in existing where record.identifier == pack.identifier && hiding.contains(record.version) {
                // Hidden, never deleted — attempt history still points at these problems.
                record.isHidden = true
            }
            // Saved together with the new version, so a failed save rolls the hiding back too.
            let count = try write(validated)
            return .superseded(
                identifier: pack.identifier,
                version: pack.version,
                problems: count,
                hidden: hiding
            )
        }
    }

    /// Writes a validated pack and its problems. Called only after the plan says to. On a
    /// failed save every pending change — the new records and any `isHidden` flips — is
    /// rolled back, and the import reports failure instead of success.
    private func write(_ validated: ValidatedPack) throws -> Int {
        let importedAt = clock()
        let record = PackRecord(pack: validated.pack, importedAt: importedAt)
        context.insert(record)

        let problems = validated.problems()
        for (index, problem) in problems.enumerated() {
            let problemRecord = PackProblemRecord(
                problem: problem,
                packIdentifier: validated.pack.identifier,
                version: validated.pack.version,
                index: index,
                importedAt: importedAt
            )
            problemRecord.pack = record
            context.insert(problemRecord)
        }
        do {
            try context.commit(using: save)
        } catch {
            throw PackImportError.saveFailed(underlying: error.localizedDescription)
        }
        return problems.count
    }

    /// Every visible imported problem, for the selector to mix in.
    func visibleProblems() throws -> [GeneratedProblem] {
        try problems(includingHidden: false)
    }

    /// Imported problems, optionally including superseded (hidden) versions — those are no
    /// longer drawn, but the attempt log still references them, so Sessions resolves them.
    func problems(includingHidden: Bool) throws -> [GeneratedProblem] {
        try context.fetchOrThrow(FetchDescriptor<PackRecord>())
            .filter { includingHidden || !$0.isHidden }
            .sorted { ($0.identifier, $0.version) < ($1.identifier, $1.version) }
            .flatMap { ($0.problems ?? []).sorted { $0.index < $1.index } }
            .compactMap(\.problem)
    }
}
