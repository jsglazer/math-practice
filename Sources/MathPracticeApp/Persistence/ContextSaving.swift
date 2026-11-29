//  ContextSaving.swift
//  The one way the app shell commits a SwiftData change.
//
//  Every store used to call `try? context.save()`, so a failed save — disk full, a schema
//  or migration fault, a CloudKit-backed store refusing a write — vanished: an attempt was
//  dropped from the append-only log, or a pack import reported success, and the user was
//  never told. Now a save either succeeds or rolls the context back to its last committed
//  state and throws, so what the UI says happened is what is actually in the store.

import Foundation
import SwiftData

/// How a store commits. Injected so tests can make a save fail on demand.
typealias ContextSave = @MainActor (ModelContext) throws -> Void

enum ContextSaving {
    /// The real thing.
    static let live: ContextSave = { try $0.save() }
}

/// A store operation that could not be completed.
enum PersistenceError: Error, LocalizedError, Equatable {
    case saveFailed(String)
    case fetchFailed(String)

    var errorDescription: String? {
        switch self {
        case let .saveFailed(detail): return "Could not save to the practice database: \(detail)"
        case let .fetchFailed(detail): return "Could not read the practice database: \(detail)"
        }
    }
}

extension ModelContext {
    /// Saves through `save`, or — if it throws — discards every unsaved change and throws
    /// `PersistenceError.saveFailed`, leaving the context exactly as it was last committed.
    @MainActor
    func commit(using save: ContextSave) throws {
        do {
            try save(self)
        } catch {
            rollback()
            throw PersistenceError.saveFailed(error.localizedDescription)
        }
    }

    /// `fetch`, with the underlying error wrapped as `PersistenceError.fetchFailed`.
    @MainActor
    func fetchOrThrow<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) throws -> [Model] {
        do {
            return try fetch(descriptor)
        } catch {
            throw PersistenceError.fetchFailed(error.localizedDescription)
        }
    }
}
