import XCTest
@testable import ClearToneEngine

final class InputRoutingTests: XCTestCase {
    func testExplicitStopRestoresOriginalDefaultAndClearsRouting() throws {
        let fixture = try RouteFixture()
        fixture.publisher.snapshot.followSystemInput = false
        fixture.publisher.snapshot.selectedInputId = "built-in"
        fixture.controller.stopProcessing()
        XCTAssertEqual(fixture.hardware.writes, ["virtual", "usb"])
        XCTAssertEqual(fixture.publisher.snapshot.systemInputId, "usb")
        XCTAssertEqual(fixture.publisher.snapshot.phase, .idle)
        XCTAssertFalse(fixture.publisher.snapshot.virtualMicrophone.enabled)
        XCTAssertNil(fixture.publisher.snapshot.lastError)
        fixture.controller.stopProcessing()
        XCTAssertEqual(fixture.hardware.writes.count, 2)
    }

    func testStopPreservesNewSystemChoiceEvenBeforeListenerRuns() throws {
        let fixture = try RouteFixture()
        fixture.hardware.current = "built-in"
        fixture.controller.stopProcessing()
        XCTAssertEqual(fixture.hardware.writes, ["virtual"])
        XCTAssertEqual(fixture.publisher.snapshot.systemInputId, "built-in")
    }

    func testStopDoesNotTakeOwnershipOfPreexistingVirtualDefault() throws {
        let fixture = try RouteFixture(current: "virtual")
        fixture.controller.stopProcessing()
        XCTAssertTrue(fixture.hardware.writes.isEmpty)
        XCTAssertFalse(fixture.publisher.snapshot.virtualMicrophone.enabled)
    }

    func testDisconnectUsesAvailablePhysicalFallback() throws {
        let fixture = try RouteFixture()
        fixture.hardware.inputs = ["virtual", "built-in"]
        fixture.controller.stopProcessing()
        XCTAssertEqual(fixture.hardware.current, "built-in")
        XCTAssertEqual(fixture.publisher.snapshot.selectedInputId, "built-in")
    }

    func testStopWithNoPhysicalDeviceReportsFailureAndStillStops() throws {
        let fixture = try RouteFixture()
        fixture.hardware.inputs = ["virtual"]
        fixture.controller.stopProcessing()
        XCTAssertEqual(fixture.hardware.writes, ["virtual"])
        XCTAssertEqual(fixture.publisher.snapshot.phase, .idle)
        XCTAssertFalse(fixture.publisher.snapshot.virtualMicrophone.enabled)
        XCTAssertNotNil(fixture.publisher.snapshot.lastError)
    }

    func testInternalRestartKeepsRouteUntilCancellationOrFailure() throws {
        let fixture = try RouteFixture()
        fixture.controller.stopProcessing(forRestart: true)
        XCTAssertEqual(fixture.hardware.current, "virtual")
        XCTAssertTrue(fixture.publisher.snapshot.virtualMicrophone.enabled)
        fixture.publisher.snapshot.phase = .starting
        fixture.controller.fail(message: "Capture failed")
        XCTAssertEqual(fixture.hardware.current, "usb")
        XCTAssertFalse(fixture.publisher.snapshot.virtualMicrophone.enabled)
        XCTAssertEqual(fixture.publisher.snapshot.phase, .error)
    }
}

private final class FakeInputs {
    var current = "usb"
    var inputs = ["virtual", "built-in", "usb"]
    var writes: [String] = []

    var hardware: InputHardware {
        InputHardware(
            defaultUID: { self.current },
            virtualUID: { "virtual" },
            inputs: { defaultUID in
                self.inputs.map {
                    AudioInputDevice(id: $0, name: $0, manufacturer: "Test", isDefault: $0 == defaultUID)
                }
            },
            setDefault: { uid in
                self.writes.append(uid)
                self.current = uid
            }
        )
    }
}

private struct RouteFixture {
    let hardware = FakeInputs()
    let publisher = EngineStatePublisher()
    let controller: AudioEngineController

    init(current: String = "usb") throws {
        hardware.current = current
        let devices = AudioDeviceManager(publisher: publisher, hardware: hardware.hardware)
        let processor = RNNoiseProcessor(publisher: publisher, virtualOutput: VirtualMicrophoneOutput())
        controller = AudioEngineController(publisher: publisher, deviceManager: devices, noiseProcessor: processor)
        devices.refreshAudioEnvironment()
        try devices.routeToVirtualMicrophone()
        publisher.snapshot.phase = .processing
        publisher.snapshot.virtualMicrophone.enabled = true
    }
}
