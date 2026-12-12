import Foundation

/// Pure, headless-testable mic-selection decisions for `AudioModel.fetchInputDevices()`.
///
/// Why this exists: the scan kept whatever was selected for as long as that device was still
/// present, and only fell back to the system default when it vanished. That strands the app on the
/// fallback forever — AirPods put away (selection falls back to the built-in mic), then put back in
/// (the built-in mic is still present -> early return -> the AirPods are never reconsidered), so
/// the user has to re-pick their mic in the popover before every meeting.
///
/// Kept OUT of `AudioModel` (which is AVFoundation/CoreAudio-bound and not headlessly testable) on
/// purpose: the decisions live here and `swift test` exercises them on any host, matching the
/// project's "keep risky logic in tested statics" rule (`IncomingTapLogic`, `VirtualMicRouting`).
public enum InputDeviceSelection {

    /// Minimal, framework-free view of one input device.
    public struct Device: Equatable {
        public let uid: String
        public let name: String

        public init(uid: String, name: String) {
            self.uid = uid
            self.name = name
        }
    }

    /// What to do with the current selection.
    public enum Selection: Equatable {
        /// Leave the selection untouched.
        case keep
        /// Select this UID (empty string clears the selection when no inputs exist).
        case set(String)
    }

    /// The new selection plus the memory to carry into the next scan.
    public struct Resolution: Equatable {
        public let selection: Selection
        /// The device to restore if it comes back: the active selection we just lost, else the
        /// memory passed in.
        public let rememberedUID: String
        public let rememberedName: String

        public init(selection: Selection, rememberedUID: String, rememberedName: String) {
            self.selection = selection
            self.rememberedUID = rememberedUID
            self.rememberedName = rememberedName
        }
    }

    /// True when `device` was absent from the previous scan, i.e. it just (re)appeared.
    public static func appeared(_ device: Device, previousUIDs: Set<String>) -> Bool {
        !previousUIDs.contains(device.uid)
    }

    /// Resolve the mic to use for one device scan.
    ///
    /// Rules, in order:
    /// 1. A remembered device that just (re)appeared wins — restore it even though the fallback we
    ///    are currently sitting on is still present.
    /// 2. A device that vanished while it was the ACTIVE selection is remembered, so rule 1 can put
    ///    it back. Only the active selection is remembered, so a deliberate manual pick is never
    ///    overridden by a later reconnect.
    /// 3. Otherwise keep the current selection while it is still present.
    /// 4. Otherwise fall back to the system default, else the first device, else clear.
    public static func resolve(devices: [Device],
                               previousUIDs: Set<String>,
                               currentUID: String,
                               currentName: String?,
                               rememberedUID: String,
                               rememberedName: String,
                               defaultUID: String?) -> Resolution {

        let currentStillPresent = !currentUID.isEmpty && devices.contains { $0.uid == currentUID }

        // Rule 2 — the active selection just vanished: remember it (and the name we last saw).
        var nextRememberedUID = rememberedUID
        var nextRememberedName = rememberedName
        if !currentUID.isEmpty && !currentStillPresent {
            nextRememberedUID = currentUID
            nextRememberedName = currentName ?? rememberedName
        }

        // Rule 1 — a remembered device just (re)appeared: restore it. Match by UID, and fall back
        // to the remembered name because a Bluetooth device can come back under a re-enumerated
        // UID (AirPods are the motivating case).
        if !nextRememberedUID.isEmpty || !nextRememberedName.isEmpty {
            let restored = devices.first { device in
                appeared(device, previousUIDs: previousUIDs)
                    && (device.uid == nextRememberedUID
                        || (!nextRememberedName.isEmpty && device.name == nextRememberedName))
            }
            if let restored {
                // Trust the freshly enumerated UID/name from here on: the device may have
                // re-enumerated, and a stale UID would stop matching next scan.
                return Resolution(selection: .set(restored.uid),
                                  rememberedUID: restored.uid,
                                  rememberedName: restored.name)
            }
        }

        // Rule 3 — nothing to restore: keep the selection while it is still present.
        if currentStillPresent {
            return Resolution(selection: .keep,
                              rememberedUID: nextRememberedUID,
                              rememberedName: nextRememberedName)
        }

        // Rule 4 — fall back to the system default, else the first device, else clear.
        if let defaultUID, devices.contains(where: { $0.uid == defaultUID }) {
            return Resolution(selection: .set(defaultUID),
                              rememberedUID: nextRememberedUID,
                              rememberedName: nextRememberedName)
        }
        if let first = devices.first {
            return Resolution(selection: .set(first.uid),
                              rememberedUID: nextRememberedUID,
                              rememberedName: nextRememberedName)
        }
        return Resolution(selection: .set(""),
                          rememberedUID: nextRememberedUID,
                          rememberedName: nextRememberedName)
    }
}
