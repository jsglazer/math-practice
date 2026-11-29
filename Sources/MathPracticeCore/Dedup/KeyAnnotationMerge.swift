//  KeyAnnotationMerge.swift
//  What survives when two devices annotated the same Key problem before syncing.
//
//  Key-problem records are keyed by `problemID`, so a star or note taken on the same
//  problem on two offline devices arrives as two records with one dedupe key. The dedup
//  pass keeps one of them; this decides what that survivor must carry so neither device's
//  star or note is thrown away with the record it rode in on.

import Foundation

/// The user-editable half of a Key-problem record.
public struct KeyAnnotation: Hashable, Sendable {
    public let note: String
    public let isKey: Bool
    public let updatedAt: Date

    public init(note: String, isKey: Bool, updatedAt: Date) {
        self.note = note
        self.isKey = isKey
        self.updatedAt = updatedAt
    }
}

public enum KeyAnnotationMerge {
    /// Separates notes from different copies in the merged note.
    public static let noteSeparator = "\n\n"

    /// Merges every copy of one Key problem into the annotation the survivor keeps.
    ///
    /// Starred if any copy was starred; every distinct non-empty note kept, oldest edit
    /// first; the latest edit time. Order-independent — the copies are sorted before they
    /// are combined — so every device computes the same merge from the same set, and
    /// idempotent, so merging the one survivor again changes nothing.
    public static func merge(_ copies: [KeyAnnotation]) -> KeyAnnotation {
        let ordered = copies.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
            return lhs.note < rhs.note
        }
        var seen: Set<String> = []
        var notes: [String] = []
        for copy in ordered {
            let trimmed = copy.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            notes.append(copy.note)
        }
        return KeyAnnotation(
            note: notes.joined(separator: noteSeparator),
            isKey: copies.contains { $0.isKey },
            updatedAt: copies.map(\.updatedAt).max() ?? .distantPast
        )
    }
}
