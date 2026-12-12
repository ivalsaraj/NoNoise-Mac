import XCTest
@testable import Core

/// Host unit tests for the pure mic-selection decisions (`InputDeviceSelection`). These run on ANY
/// host — no AVCaptureDevice, no CoreAudio — mirroring `IncomingTapLogicTests`.
final class InputDeviceSelectionTests: XCTestCase {

    private let builtIn = InputDeviceSelection.Device(uid: "BUILTIN", name: "MacBook Pro Microphone")
    private let airPods = InputDeviceSelection.Device(uid: "AIRPODS", name: "AirPods Pro")
    private let usbMic = InputDeviceSelection.Device(uid: "USB", name: "USB Microphone")

    // MARK: baseline behaviour (unchanged by the fix)

    func testKeepsSelectionWhenStillPresent() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .keep)
        XCTAssertEqual(result.rememberedUID, "")
    }

    func testFallsBackToSystemDefaultWhenActiveDeviceVanishes() {
        let result = InputDeviceSelection.resolve(devices: [builtIn],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("BUILTIN"))
        XCTAssertEqual(result.rememberedUID, "AIRPODS")
        XCTAssertEqual(result.rememberedName, "AirPods Pro")
    }

    func testFallsBackToFirstDeviceWhenDefaultIsNotInList() {
        let result = InputDeviceSelection.resolve(devices: [usbMic],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "MISSING")
        XCTAssertEqual(result.selection, .set("USB"))
    }

    func testClearsSelectionWhenNoInputsExist() {
        let result = InputDeviceSelection.resolve(devices: [],
                                                  previousUIDs: ["AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: nil)
        XCTAssertEqual(result.selection, .set(""))
        XCTAssertEqual(result.rememberedUID, "AIRPODS")
    }

    func testFirstScanFollowsSystemDefault() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: [],
                                                  currentUID: "",
                                                  currentName: nil,
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "AIRPODS")
        XCTAssertEqual(result.selection, .set("AIRPODS"))
    }

    // MARK: the regression — a mic that comes back must be reconsidered

    func testRestoresRememberedDeviceWhenItReappears() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "AIRPODS",
                                                  rememberedName: "AirPods Pro",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("AIRPODS"))
        XCTAssertEqual(result.rememberedUID, "AIRPODS")
    }

    func testFullPutAwayAndReturnSequence() {
        let away = InputDeviceSelection.resolve(devices: [builtIn],
                                                previousUIDs: ["BUILTIN", "AIRPODS"],
                                                currentUID: "AIRPODS",
                                                currentName: "AirPods Pro",
                                                rememberedUID: "",
                                                rememberedName: "",
                                                defaultUID: "BUILTIN")
        XCTAssertEqual(away.selection, .set("BUILTIN"))

        let back = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                previousUIDs: ["BUILTIN"],
                                                currentUID: "BUILTIN",
                                                currentName: "MacBook Pro Microphone",
                                                rememberedUID: away.rememberedUID,
                                                rememberedName: away.rememberedName,
                                                defaultUID: "BUILTIN")
        XCTAssertEqual(back.selection, .set("AIRPODS"))

        let steady = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: back.rememberedUID,
                                                  rememberedName: back.rememberedName,
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(steady.selection, .keep)
    }

    func testRestoresByNameWhenTheDeviceReEnumeratesWithANewUID() {
        let renumbered = InputDeviceSelection.Device(uid: "AIRPODS-NEW", name: "AirPods Pro")
        let result = InputDeviceSelection.resolve(devices: [builtIn, renumbered],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "AIRPODS-OLD",
                                                  rememberedName: "AirPods Pro",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("AIRPODS-NEW"))
        XCTAssertEqual(result.rememberedUID, "AIRPODS-NEW")
    }

    // MARK: a deliberate manual pick must never be overridden

    func testAnUnrelatedDeviceAppearingDoesNotStealTheSelection() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, usbMic],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .keep)
    }

    func testManualPickSurvivesAirPodsLeavingAndReturning() {
        let leaving = InputDeviceSelection.resolve(devices: [builtIn],
                                                   previousUIDs: ["BUILTIN", "AIRPODS"],
                                                   currentUID: "BUILTIN",
                                                   currentName: "MacBook Pro Microphone",
                                                   rememberedUID: "",
                                                   rememberedName: "",
                                                   defaultUID: "BUILTIN")
        XCTAssertEqual(leaving.selection, .keep)
        XCTAssertEqual(leaving.rememberedUID, "")

        let returning = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                     previousUIDs: ["BUILTIN"],
                                                     currentUID: "BUILTIN",
                                                     currentName: "MacBook Pro Microphone",
                                                     rememberedUID: leaving.rememberedUID,
                                                     rememberedName: leaving.rememberedName,
                                                     defaultUID: "BUILTIN")
        XCTAssertEqual(returning.selection, .keep)
    }

    // MARK: appeared(_:)

    func testAppearedReportsOnlyDevicesAbsentFromThePreviousScan() {
        XCTAssertTrue(InputDeviceSelection.appeared(airPods, previousUIDs: ["BUILTIN"]))
        XCTAssertFalse(InputDeviceSelection.appeared(airPods, previousUIDs: ["BUILTIN", "AIRPODS"]))
    }
}
