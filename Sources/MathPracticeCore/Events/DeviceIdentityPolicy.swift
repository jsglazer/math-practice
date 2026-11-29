//  DeviceIdentityPolicy.swift
//  When the per-device identifier has to be minted afresh.
//
//  An event's dedupe identity is `(kind, deviceID, ordinal)`, and the ordinal continues
//  from the highest one this device has in its local store. That is only sound while the
//  identifier belongs to exactly one live install. Two ways break it: the preferences that
//  hold the identifier are carried to a second machine (device-to-device restore, Migration
//  Assistant) while the first stays in use, or the local store is reset while the
//  preferences survive. In both, two genuine events can share a key and the dedup pass
//  would delete one. This decides, purely from facts the shell gathers, when to re-mint.

import Foundation

public enum DeviceIdentityPolicy {
    /// Why a fresh identifier is needed. `nil` from `reasonToMint` means keep the stored one.
    public enum MintReason: Hashable, Sendable {
        /// Nothing stored yet — a first launch.
        case noStoredIdentifier
        /// The identifier was minted on different hardware: it was restored or migrated here.
        case hardwareChanged
        /// The local store holds no event written under this identifier, so nothing depends on
        /// continuing its ordinals — and a reset store would otherwise restart them at 0.
        case noLocalEvents
    }

    /// Decides whether to keep the stored identifier.
    ///
    /// - Parameters:
    ///   - storedIdentifier: The identifier in preferences, if any.
    ///   - storedFingerprint: The hardware fingerprint recorded when it was minted, if any.
    ///     Identifiers minted before fingerprints existed have none and are adopted as-is.
    ///   - currentFingerprint: This hardware's fingerprint, if the platform offers one.
    ///   - localEventCount: Events in the local store written under `storedIdentifier`.
    public static func reasonToMint(
        storedIdentifier: String?,
        storedFingerprint: String?,
        currentFingerprint: String?,
        localEventCount: Int
    ) -> MintReason? {
        guard let storedIdentifier, !storedIdentifier.isEmpty else { return .noStoredIdentifier }
        if let storedFingerprint, let currentFingerprint, storedFingerprint != currentFingerprint {
            return .hardwareChanged
        }
        if localEventCount == 0 { return .noLocalEvents }
        return nil
    }
}
