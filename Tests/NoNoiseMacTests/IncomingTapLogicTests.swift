import XCTest
import CoreAudio
@testable import Core

/// Host unit tests for the pure, ungated decisions behind the tap-based Clean Incoming path
/// (`IncomingTapLogic`). These run on ANY host (no macOS 14.4 gate, no CoreAudio objects) — the
/// risky realtime/HAL code stays in the `@available` engine, the decisions live here and are tested.
final class IncomingTapLogicTests: XCTestCase {

    // MARK: own-process-object validity (global-exclude tap must NOT be built around an unknown id)

    func testValidProcessObjectRequiresNoErrAndRealID() {
        XCTAssertTrue(IncomingTapLogic.isValidProcessObject(status: noErr, id: AudioObjectID(42)))
    }

    func testInvalidWhenStatusIsError() {
        XCTAssertFalse(IncomingTapLogic.isValidProcessObject(status: OSStatus(-1), id: AudioObjectID(42)))
    }

    func testInvalidWhenIDIsZero() {
        XCTAssertFalse(IncomingTapLogic.isValidProcessObject(status: noErr, id: AudioObjectID(0)))
    }

    func testInvalidWhenIDIsUnknown() {
        XCTAssertFalse(IncomingTapLogic.isValidProcessObject(status: noErr,
                                                             id: AudioObjectID(kAudioObjectUnknown)))
    }

    // MARK: re-pin vs full-rebuild on default-output / hardware change

    func testRepinWhenTapStillAlive() {
        XCTAssertEqual(IncomingTapLogic.repinDecision(tapAlive: true), .repin)
    }

    func testRebuildWhenTapDied() {
        XCTAssertEqual(IncomingTapLogic.repinDecision(tapAlive: false), .rebuild)
    }

    // MARK: per-app NoNoise Mic targeting (#21)

    func testDisplayNameStripsHelperSuffixesAndFallsBackToPid() {
        XCTAssertEqual(IncomingTapLogic.displayName(bundleID: "org.chromium.Chromium.helper", pid: 10), "Chromium")
        XCTAssertEqual(IncomingTapLogic.displayName(bundleID: "us.zoom.xos.AudioHelper", pid: 11), "xos")
        XCTAssertEqual(IncomingTapLogic.displayName(bundleID: nil, pid: 42), "pid 42")
        XCTAssertEqual(IncomingTapLogic.displayName(bundleID: "   ", pid: 99), "pid 99")
    }

    func testTargetsKeepsOnlyNoNoiseMicInputsExcludesSelfAndSortsDeduped() {
        let micID = AudioObjectID(700)
        let ownID = AudioObjectID(100)
        let records = [
            IncomingTapLogic.ProcessRecord(objectID: ownID, pid: 1, bundleID: "com.ivalsaraj.NoNoiseMac", inputDeviceIDs: [micID]),
            IncomingTapLogic.ProcessRecord(objectID: 300, pid: 3, bundleID: "org.chromium.Chromium.helper", inputDeviceIDs: [micID]),
            IncomingTapLogic.ProcessRecord(objectID: 200, pid: 2, bundleID: "com.spotify.client", inputDeviceIDs: [AudioObjectID(999)]),
            IncomingTapLogic.ProcessRecord(objectID: 250, pid: 4, bundleID: "com.tinyspeck.slackmacgap", inputDeviceIDs: [micID]),
            IncomingTapLogic.ProcessRecord(objectID: 300, pid: 3, bundleID: "org.chromium.Chromium.helper", inputDeviceIDs: [micID]),
        ]
        let targets = IncomingTapLogic.targets(processes: records, noNoiseMicDeviceID: micID, ownProcessObjectID: ownID)
        XCTAssertEqual(targets, [
            IncomingTapLogic.Target(objectID: 250, name: "slackmacgap"),
            IncomingTapLogic.Target(objectID: 300, name: "Chromium"),
        ])
        XCTAssertEqual(IncomingTapLogic.targets(processes: records, noNoiseMicDeviceID: nil, ownProcessObjectID: ownID), [])
    }

    func testMembershipActionTransitions() {
        XCTAssertEqual(IncomingTapLogic.membershipAction(current: [], new: []), .none)
        XCTAssertEqual(IncomingTapLogic.membershipAction(current: [10], new: [10]), .none)
        XCTAssertEqual(IncomingTapLogic.membershipAction(current: [], new: [10]), .build)
        XCTAssertEqual(IncomingTapLogic.membershipAction(current: [10], new: [10, 20]), .retarget)
        XCTAssertEqual(IncomingTapLogic.membershipAction(current: [10], new: []), .teardown)
    }

    func testStatusCaptionSharedAcrossStates() {
        XCTAssertNil(IncomingTapLogic.statusCaption(.off))
        XCTAssertEqual(IncomingTapLogic.statusCaption(.waiting, driverInstalled: true),
                       "Waiting for an app using NoNoise Mic")
        XCTAssertEqual(IncomingTapLogic.statusCaption(.waiting, driverInstalled: false),
                       "Needs NoNoise Mic — run ./install-driver.sh")
        XCTAssertEqual(IncomingTapLogic.statusCaption(.cleaning, targets: ["Chromium", "Chromium", "Zoom"]),
                       "Cleaning Chromium, Zoom")
        XCTAssertEqual(IncomingTapLogic.statusCaption(.cleaning, targets: []),
                       "Cleaning incoming audio")
    }
}
