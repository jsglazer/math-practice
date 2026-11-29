//  AppModel+Derived.swift
//  Read-only views over `AppModel`'s in-memory state: nothing here writes to a store or
//  mutates the model, so it lives apart from the actions in `AppModel.swift`.

import Foundation
import MathPracticeCore

extension AppModel {
    /// Regenerates the exact problem instance `entry` was posed with, when enough was
    /// captured to do so — `nil` for entries logged before problems carried a `seed`.
    /// Imported pack problems are fixed, so they are looked up rather than regenerated.
    func regenerate(_ entry: SessionEntry) -> GeneratedProblem? {
        guard let templateID = entry.templateID else { return nil }
        if let packProblem = packProblemsByTemplate[templateID] { return packProblem }
        guard let key = entry.key,
              let difficulty = entry.difficulty,
              let seed = entry.seed,
              let resolved = registry.resolve(templateID) else { return nil }
        return resolved.template.generate(topicID: key.topic, difficulty: difficulty, seed: seed)
    }

    var subTypesForSelectedTopic: [SubType] {
        guard let selectedTopic, let topic = registry.topic(selectedTopic) else { return [] }
        return topic.subTypes
    }

    /// The level the ladder would pose next for the current selection.
    var effectiveDifficulty: Int {
        guard useAdaptiveDifficulty else { return chosenDifficulty }
        guard let topic = selectedTopic, let subType = selectedSubType else { return chosenDifficulty }
        return ladder.level(for: PracticeKey(topic: topic, subType: subType))
    }

    // MARK: Key problems

    /// Reads `keyProblems` — the in-memory, `@Observable`-tracked cache — rather than hitting
    /// `keyProblemStore` directly. A SwiftData fetch isn't an observable property access, so a
    /// view that only ever called into the store here would never be told to re-render when a
    /// flag changed: the star would silently go stale until something unrelated forced a redraw.
    func isKey(_ problemID: String?) -> Bool {
        guard let problemID else { return false }
        return keyProblems.contains { $0.problemID == problemID }
    }

    /// A problem's note, whether or not it's starred Key.
    func keyNote(for problemID: String) -> String? {
        noteRecords.first { $0.problemID == problemID }?.note
    }

    // MARK: Classes and ActivityWatch

    func worksheetClassTag(_ worksheetID: UUID) -> String? {
        worksheetClassTags[worksheetID]
    }

    /// The class the work on screen counts toward right now.
    var activeClassName: String {
        let worksheetTag = activeTab == .worksheets ? openWorksheetID.flatMap(worksheetClassTag) : nil
        return ActivityClass.resolve(
            worksheetTag: worksheetTag,
            sessionTag: sessionClassTag,
            defaultClass: defaultClassName
        )
    }

    /// What the ActivityWatch heartbeat reports for the screen as it is now.
    var activityContext: ActivityContext {
        let selection: ActivityContextBuilder.Selection
        let level: Int
        if customMixEnabled {
            selection = .customMix(subtypes: sortedCustomMixKeys.map { registry.displayName(for: $0) })
            level = customMixDifficulty
        } else {
            let topic = selectedTopic.flatMap { registry.topic($0) }
            let subType = selectedSubType.flatMap { id in topic?.subTypes.first { $0.id == id } }
            selection = .pickers(topic: topic?.displayName, subtype: subType?.displayName)
            level = effectiveDifficulty
        }
        return ActivityContextBuilder.make(
            tab: activeTab,
            selection: selection,
            level: level,
            problemID: activeTab == .practice ? currentProblem?.problemID : nil,
            className: activeClassName
        )
    }
}
