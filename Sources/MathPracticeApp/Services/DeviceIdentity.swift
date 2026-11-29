//  DeviceIdentity.swift
//  A stable per-device identifier, used in the total event ordering and the dedupe key.
//
//  This is the one thing UserDefaults holds that is not a UI preference — and it is still
//  strictly device-local: it never participates in resolving a derived value, it only
//  labels which device appended an event so the ordering can be total.
//
//  Preferences can outlive the install they belong to: a device-to-device restore or
//  Migration Assistant carries them to new hardware while the old device stays in use, and
//  a reset store leaves them behind with no events. Either way two genuine events could
//  share `(kind, deviceID, ordinal)` and the dedup pass would delete one. So the identifier
//  is recorded with a fingerprint of the hardware it was minted on, and re-minted whenever
//  `DeviceIdentityPolicy` says it can no longer be trusted to be unique.

import Foundation
import MathPracticeCore
#if os(macOS)
import IOKit
#else
import UIKit
#endif

enum DeviceIdentity {
    private static let key = "com.jsglazer.MathPractice.deviceIdentifier"
    private static let fingerprintKey = "com.jsglazer.MathPractice.deviceFingerprint"

    /// The identifier for this device: the stored one while it is trustworthy, otherwise a
    /// freshly minted one (recorded with this hardware's fingerprint).
    ///
    /// - Parameter localEventCount: Events in the local store under a given identifier, or
    ///   `nil` if the store could not be read — in which case the identifier is kept rather
    ///   than re-minted on a guess.
    @MainActor
    static func current(
        defaults: UserDefaults = .standard,
        fingerprint: String? = HardwareFingerprint.current(),
        localEventCount: (String) -> Int?
    ) -> String {
        let stored = defaults.string(forKey: key)
        let reason = DeviceIdentityPolicy.reasonToMint(
            storedIdentifier: stored,
            storedFingerprint: defaults.string(forKey: fingerprintKey),
            currentFingerprint: fingerprint,
            localEventCount: stored.flatMap(localEventCount) ?? 1
        )
        if let stored, reason == nil {
            // Adopt the fingerprint for identifiers minted before fingerprints existed.
            if defaults.string(forKey: fingerprintKey) == nil, let fingerprint {
                defaults.set(fingerprint, forKey: fingerprintKey)
            }
            return stored
        }
        let minted = UUID().uuidString
        defaults.set(minted, forKey: key)
        defaults.set(fingerprint, forKey: fingerprintKey)
        return minted
    }
}

/// A value identifying the hardware this install runs on, which a restore or migration
/// does not carry over.
enum HardwareFingerprint {
    @MainActor
    static func current() -> String? {
        #if os(macOS)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let property = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )
        return property?.takeRetainedValue() as? String
        #else
        // Reset by a restore onto a different device — exactly the case to detect.
        return UIDevice.current.identifierForVendor?.uuidString
        #endif
    }
}
