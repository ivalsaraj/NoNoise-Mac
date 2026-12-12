import Foundation
import CoreAudio

/// Effective state of the Clean Incoming feature, surfaced to the UI. The toggle binds to THIS
/// (never the raw persisted flag) so it can't lie: `start()` may fail (TCC denied, own-process
/// unresolved, tap/aggregate creation failed) and the owner then retains NO engine. See the spec's
/// "Canonical effective status — never a lying toggle".
public enum IncomingCleanupStatus: Equatable {
    /// OS < 14.4 — the process-tap path is unavailable; the toggle is disabled.
    case unavailable
    /// Feature off (user has not enabled it).
    case off
    /// Armed, but no app is currently routing its mic through NoNoise Mic (zero-cost idle).
    case waiting
    /// Engine is genuinely running (capturing + cleaning + playing).
    case cleaning
    /// User enabled it but `start()` returned false (commonly first-run TCC denial). The toggle
    /// stays on so granting permission + re-toggling retries.
    case failed
}

/// Pure, headless-testable decisions for the tap-based incoming path. Kept OUT of the
/// `@available(macOS 14.4, *)` engine so `swift test` exercises them on any host (mirrors the
/// project's "keep risky logic in tested statics" rule). Imports only Foundation + CoreAudio types.
public enum IncomingTapLogic {

    /// Validity predicate for NoNoise's own audio process object
    /// (`kAudioHardwarePropertyTranslatePIDToProcessObject`). A global-exclude tap built around an
    /// UNKNOWN own-process id would exclude *nothing* and re-capture/mute our own cleaned playback
    /// (feedback / self-mute). So `start()` must hard-fail unless this is true.
    public static func isValidProcessObject(status: OSStatus, id: AudioObjectID) -> Bool {
        status == noErr && id != AudioObjectID(kAudioObjectUnknown) && id != 0
    }

    /// What to do when the default output changes (or hardware changes) while the engine runs.
    public enum RepinAction: Equatable {
        /// Tap + aggregate are still alive — just re-point the playback output unit (cheap, bumpless).
        case repin
        /// The tap/aggregate itself died — tear down fully and rebuild.
        case rebuild
    }

    /// Re-pin vs full-rebuild decision: re-pin unless the capture side (tap/aggregate) has died.
    public static func repinDecision(tapAlive: Bool) -> RepinAction {
        tapAlive ? .repin : .rebuild
    }

    // MARK: - Per-app NoNoise Mic targeting (#21)

    /// Plain-value snapshot of one `kAudioHardwarePropertyProcessObjectList` entry.
    public struct ProcessRecord: Equatable {
        public let objectID: AudioObjectID
        public let pid: pid_t
        public let bundleID: String?
        public let inputDeviceIDs: [AudioObjectID]

        public init(objectID: AudioObjectID, pid: pid_t, bundleID: String?, inputDeviceIDs: [AudioObjectID]) {
            self.objectID = objectID
            self.pid = pid
            self.bundleID = bundleID
            self.inputDeviceIDs = inputDeviceIDs
        }
    }

    /// A resolved tap target process.
    public struct Target: Equatable {
        public let objectID: AudioObjectID
        public let name: String

        public init(objectID: AudioObjectID, name: String) {
            self.objectID = objectID
            self.name = name
        }
    }

    /// Transition decision when the set of apps routing through NoNoise Mic changes.
    public enum MembershipAction: Equatable {
        /// No change in target set (both empty or identical).
        case none
        /// Transitioning from idle (empty) to capturing one or more targets.
        case build
        /// Still capturing, but the target set changed — retarget the existing tap in place.
        case retarget
        /// Last target stopped using NoNoise Mic — tear down the muted tap completely.
        case teardown
    }

    private static let helperSuffixes: Set<String> = [
        "helper", "renderer", "gpu", "plugin", "audio", "utility", "network", "xpc", "service", "agent"
    ]

    /// Human-readable display name for a process bundle ID, stripping trailing helper/XPC suffixes
    /// (e.g. `org.chromium.Chromium.helper` -> `Chromium`) and falling back to `pid N`.
    public static func displayName(bundleID: String?, pid: pid_t) -> String {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "pid \(pid)"
        }
        var parts = raw.split(separator: ".").map(String.init)
        while parts.count > 1 {
            let lastLower = parts.last!.lowercased()
            let isHelper = helperSuffixes.contains(lastLower)
                || lastLower.hasPrefix("helper")
                || lastLower.hasSuffix("helper")
            if isHelper {
                parts.removeLast()
            } else {
                break
            }
        }
        return parts.last ?? "pid \(pid)"
    }

    /// Filter active processes to those holding `noNoiseMicDeviceID` as an input device (excluding
    /// NoNoise's own process object), deduplicated and sorted by `objectID` for value comparison.
    public static func targets(processes: [ProcessRecord],
                               noNoiseMicDeviceID: AudioObjectID?,
                               ownProcessObjectID: AudioObjectID) -> [Target] {
        guard let micID = noNoiseMicDeviceID,
              micID != 0,
              micID != AudioObjectID(kAudioObjectUnknown) else {
            return []
        }
        var seen = Set<AudioObjectID>()
        var matched: [Target] = []
        for proc in processes {
            guard proc.objectID != 0,
                  proc.objectID != AudioObjectID(kAudioObjectUnknown),
                  proc.objectID != ownProcessObjectID,
                  proc.inputDeviceIDs.contains(micID),
                  seen.insert(proc.objectID).inserted else {
                continue
            }
            matched.append(Target(objectID: proc.objectID,
                                  name: displayName(bundleID: proc.bundleID, pid: proc.pid)))
        }
        return matched.sorted { $0.objectID < $1.objectID }
    }

    /// Decide whether to build, retarget, tear down, or leave the tap alone.
    /// An empty `current` means "not capturing", so the engine never keeps a tap with zero targets.
    public static func membershipAction(current: [AudioObjectID], new: [AudioObjectID]) -> MembershipAction {
        if current == new { return .none }
        if current.isEmpty { return .build }
        if new.isEmpty { return .teardown }
        return .retarget
    }

    /// Shared status caption for both the popover (`ContentView`) and `SettingsView`.
    public static func statusCaption(_ status: IncomingCleanupStatus,
                                     targets: [String] = [],
                                     driverInstalled: Bool = true) -> String? {
        switch status {
        case .unavailable:
            return "Requires macOS 14.4 or later"
        case .off:
            return nil
        case .waiting:
            return driverInstalled
                ? "Waiting for an app using NoNoise Mic"
                : "Needs NoNoise Mic — run ./install-driver.sh"
        case .cleaning:
            let uniqueNames = Array(NSOrderedSet(array: targets)) as? [String] ?? targets
            if uniqueNames.isEmpty {
                return "Cleaning incoming audio"
            }
            return "Cleaning \(uniqueNames.joined(separator: ", "))"
        case .failed:
            return "Couldn’t start — allow audio capture in System Settings ▸ Privacy & Security"
        }
    }
}
