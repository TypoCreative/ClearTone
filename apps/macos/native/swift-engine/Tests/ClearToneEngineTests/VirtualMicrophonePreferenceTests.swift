import XCTest
@testable import ClearToneEngine

final class VirtualMicrophonePreferenceTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "ClearToneTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func snapshot(_ phase: EnginePhase, enabled: Bool = true) -> EngineSnapshot {
        var state = EngineStatePublisher().snapshot
        state.phase = phase
        state.virtualMicrophone.available = true
        state.virtualMicrophone.enabled = enabled
        return state
    }

    func testUnverifiedLegacyRequestDoesNotStartCaptureAfterUpgrade() throws {
        let defaults = try isolatedDefaults()
        defaults.set(true, forKey: "virtualMicrophoneEnabled")
        XCTAssertFalse(VirtualMicrophonePreference(defaults: defaults).shouldRestore)
    }

    func testFailedPermissionAndRoutingRequestsAreNotRestored() throws {
        for error: Error in [
            VirtualMicrophoneError.microphonePermissionRequired,
            AudioDeviceError.cannotSetSystemInput(-1)
        ] {
            let defaults = try isolatedDefaults()
            var preference = VirtualMicrophonePreference(defaults: defaults)
            preference.request(true)
            var failed = snapshot(.idle, enabled: false)
            failed.lastError = error.localizedDescription
            preference.observe(failed)
            preference.observe(snapshot(.processing, enabled: false))
            XCTAssertFalse(VirtualMicrophonePreference(defaults: defaults).shouldRestore)
        }
    }

    func testFailedAutoRestoreClearsPreviousSuccess() throws {
        let defaults = try isolatedDefaults()
        var preference = VirtualMicrophonePreference(defaults: defaults)
        preference.request(true)
        preference.observe(snapshot(.processing))
        var restored = VirtualMicrophonePreference(defaults: defaults)
        XCTAssertTrue(restored.shouldRestore)
        restored.request(true)
        restored.observe(snapshot(.starting))
        XCTAssertFalse(restored.shouldRestore)
        restored.observe(snapshot(.error, enabled: false))
        restored.observe(snapshot(.processing))
        XCTAssertFalse(VirtualMicrophonePreference(defaults: defaults).shouldRestore)
    }

    func testRetrySavesOnlyAfterProcessingStartsAndDisableClearsIt() throws {
        let defaults = try isolatedDefaults()
        var preference = VirtualMicrophonePreference(defaults: defaults)
        preference.request(true)
        preference.observe(snapshot(.starting))
        XCTAssertFalse(preference.shouldRestore)
        preference.observe(snapshot(.processing))
        // Internal restart or shutdown must not overwrite a successful preference.
        preference.observe(snapshot(.idle, enabled: false))
        XCTAssertTrue(VirtualMicrophonePreference(defaults: defaults).shouldRestore)
        preference.request(false)
        preference.observe(snapshot(.processing, enabled: false))
        XCTAssertFalse(VirtualMicrophonePreference(defaults: defaults).shouldRestore)
    }

    func testCancelIgnoresLateSuccess() throws {
        let defaults = try isolatedDefaults()
        var preference = VirtualMicrophonePreference(defaults: defaults)
        preference.request(true)
        preference.observe(snapshot(.starting))
        preference.request(false)
        preference.observe(snapshot(.processing))
        XCTAssertFalse(preference.shouldRestore)
    }
}
