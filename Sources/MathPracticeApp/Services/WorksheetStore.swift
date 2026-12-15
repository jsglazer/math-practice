//  WorksheetStore.swift
//  Persisting and reading back the frozen worksheets.
//
//  Exporting persists FIRST and renders the PDF from the persisted record, so the printed
//  question numbers and the self-report rows are the same ordinals by construction.

import Foundation
import MathPracticeCore
import SwiftData

@MainActor
final class WorksheetStore {
    private let context: ModelContext
    private let save: ContextSave

    init(context: ModelContext, save: @escaping ContextSave = ContextSaving.live) {
        self.context = context
        self.save = save
    }

    /// Freezes and saves a worksheet. Call this before rendering anything.
    @discardableResult
    func persist(
        name: String,
        problems: [GeneratedProblem],
        className: String? = nil,
        createdAt: Date = Date()
    ) throws -> Worksheet {
        let worksheet = WorksheetBuilder.make(
            id: UUID(),
            name: name,
            createdAt: createdAt,
            problems: problems
        )
        let record = WorksheetRecord(worksheet: worksheet)
        record.className = className
        context.insert(record)
        for question in worksheet.questions {
            let questionRecord = WorksheetQuestionRecord(question: question, createdAt: createdAt)
            questionRecord.worksheet = record
            context.insert(questionRecord)
        }
        try context.commit(using: save)
        return worksheet
    }

    /// Every saved worksheet, newest first.
    func all() throws -> [Worksheet] {
        let descriptor = FetchDescriptor<WorksheetRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try context.fetchOrThrow(descriptor).compactMap(Self.worksheet(from:))
    }

    /// Every worksheet's class tag, keyed by worksheet ID. Untagged worksheets are absent.
    func classTags() throws -> [UUID: String] {
        let records = try context.fetchOrThrow(FetchDescriptor<WorksheetRecord>())
        var tags: [UUID: String] = [:]
        for record in records {
            if let className = record.className {
                tags[record.worksheetID] = ActivityClass.canonical(className)
            }
        }
        return tags
    }

    /// Tags (or with `nil`, untags) a worksheet with the class its time counts toward.
    func setClassTag(_ className: String?, for worksheetID: UUID) throws {
        let descriptor = FetchDescriptor<WorksheetRecord>(predicate: #Predicate { $0.worksheetID == worksheetID })
        // CloudKit sync can briefly leave duplicates; tag every copy so they agree.
        for record in try context.fetchOrThrow(descriptor) {
            record.className = className
        }
        try context.commit(using: save)
    }

    static func worksheet(from record: WorksheetRecord) -> Worksheet? {
        let questions = (record.questions ?? [])
            .sorted { $0.index < $1.index }
            .compactMap(\.worksheetQuestion)
        guard !questions.isEmpty else { return nil }
        return Worksheet(
            id: record.worksheetID,
            dedupeKey: record.dedupeKey,
            name: record.name,
            createdAt: record.createdAt,
            questions: questions
        )
    }
}
