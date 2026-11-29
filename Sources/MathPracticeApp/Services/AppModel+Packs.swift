//  AppModel+Packs.swift
//  Importing problem packs. The store work is in `PackImportService`; this turns its
//  result into the message Settings shows and reloads so the new problems are drawn.

import Foundation
import MathPracticeCore

extension AppModel {
    /// Imports a pack and returns the message to show. The file is read and decoded off
    /// the main actor; a failed save reports failure and leaves the library unchanged.
    func importPack(at url: URL) async -> String {
        do {
            let result = try await packImportService.importPack(at: url)
            reload()
            switch result {
            case let .installed(identifier, version, problems):
                return "Imported \(identifier) v\(version) — \(problems) problems."
            case let .superseded(identifier, version, problems, hidden):
                let hiddenText = hidden.map(String.init).joined(separator: ", ")
                return "Imported \(identifier) v\(version) — \(problems) problems. Hid v\(hiddenText)."
            case let .alreadyInstalled(identifier, version):
                return "\(identifier) v\(version) is already installed."
            case let .refusedOlderVersion(identifier, installedVersion):
                return "Refused: \(identifier) v\(installedVersion) is already installed."
            }
        } catch {
            return error.localizedDescription
        }
    }
}
