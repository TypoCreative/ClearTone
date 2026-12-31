import CoreAudio
import AVFoundation
import Foundation

final class AudioDeviceManager: @unchecked Sendable {
    private let systemObjectID = AudioObjectID(kAudioObjectSystemObject)

    private let observedSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDefaultInputDevice,
        kAudioHardwarePropertyDevices
    ]

    private var audioListenersInstalled = false
    private var previousPhysicalDefaultInputUID: String?
    private var routedVirtualUID: String?
    private let hardware: InputHardware

    private let publisher: EngineStatePublisher
    var onProcessingDeviceChange: (() -> Void)?

    private lazy var environmentListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.handleAudioEnvironmentChange()
    }

    init(publisher: EngineStatePublisher, hardware: InputHardware = InputHardware()) {
        self.hardware = hardware
        self.publisher = publisher
    }

    // MARK: - Device Discovery

    func currentInputName() -> String? {
        publisher.snapshot.inputs.first(where: { $0.id == publisher.snapshot.selectedInputId })?.name
    }

    func refreshAudioEnvironment() {
        let rawDefaultInputId = hardware.defaultUID()
        let virtualUID = hardware.virtualUID()
        func isVirtual(_ uid: String?) -> Bool {
            guard let uid else { return false }
            return uid == VirtualMicrophoneOutput.deviceUID || uid == virtualUID
        }
        let defaultInputId = isVirtual(rawDefaultInputId)
            ? previousPhysicalDefaultInputUID ?? publisher.snapshot.selectedInputId
            : rawDefaultInputId
        if let rawDefaultInputId, !isVirtual(rawDefaultInputId) {
            previousPhysicalDefaultInputUID = rawDefaultInputId
        }
        publisher.snapshot.systemInputId = defaultInputId

        publisher.snapshot.inputs = hardware.inputs(defaultInputId)
            .filter { !isVirtual($0.id) && $0.name != VirtualMicrophoneOutput.deviceName }

        if !publisher.snapshot.followSystemInput,
           publisher.snapshot.inputs.contains(where: { $0.id == publisher.snapshot.selectedInputId }) {
            return
        }
        publisher.snapshot.selectedInputId = Self.availableInput(preferred: defaultInputId, inputs: publisher.snapshot.inputs)
        publisher.snapshot.followSystemInput = true
    }

    static func availableInput(preferred: String?, inputs: [AudioInputDevice]) -> String? {
        inputs.first(where: { $0.id == preferred })?.id ?? inputs.first?.id
    }

    func routeToVirtualMicrophone() throws {
        guard let virtualUID = hardware.virtualUID() else {
            throw AudioDeviceError.virtualMicrophoneUnavailable
        }
        let current = hardware.defaultUID()
        guard current != virtualUID else { return }
        try hardware.setDefault(virtualUID)
        previousPhysicalDefaultInputUID = current
        routedVirtualUID = virtualUID
    }

    func restorePhysicalInput() throws {
        guard let routedVirtualUID else { return }
        // Re-enumerate before restoring. A device can disappear or the user can
        // switch defaults before Core Audio delivers its change notification.
        refreshAudioEnvironment()
        guard let current = hardware.defaultUID() else {
            throw AudioDeviceError.physicalInputUnavailable
        }
        guard current == routedVirtualUID else {
            self.routedVirtualUID = nil
            return
        }
        guard let target = Self.availableInput(
            preferred: previousPhysicalDefaultInputUID ?? publisher.snapshot.selectedInputId,
            inputs: publisher.snapshot.inputs
        ) else {
            throw AudioDeviceError.physicalInputUnavailable
        }
        try hardware.setDefault(target)
        self.routedVirtualUID = nil
    }

    private func handleAudioEnvironmentChange() {
        let wasProcessing = publisher.snapshot.phase == .processing
        let previousInput = publisher.snapshot.selectedInputId
        refreshAudioEnvironment()
        if wasProcessing && previousInput != publisher.snapshot.selectedInputId {
            onProcessingDeviceChange?()
        } else {
            if !wasProcessing {
                publisher.snapshot.statusMessage = publisher.idleStatusMessage(currentInputName: currentInputName())
            }
            publisher.emitSnapshot()
        }
    }

    // MARK: - Audio Listeners

    func installAudioListeners() {
        guard !audioListenersInstalled else { return }

        for selector in observedSelectors {
            var address = CoreAudioDevices.address(selector)
            AudioObjectAddPropertyListenerBlock(systemObjectID, &address, .main, environmentListener)
        }
        audioListenersInstalled = true
    }

    func uninstallAudioListeners() {
        guard audioListenersInstalled else { return }

        for selector in observedSelectors {
            var address = CoreAudioDevices.address(selector)
            AudioObjectRemovePropertyListenerBlock(systemObjectID, &address, .main, environmentListener)
        }
        audioListenersInstalled = false
    }
}

/// Core Audio access is isolated so routing tests never change the host's input.
struct InputHardware {
    var defaultUID: () -> String? = CoreAudioDevices.defaultInputUID
    var virtualUID: () -> String? = { CoreAudioDevices.virtualMicrophone()?.uid }
    var inputs: (String?) -> [AudioInputDevice] = { defaultUID in
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInMicrophone, .externalUnknown],
            mediaType: .audio,
            position: .unspecified
        ).devices.map {
            AudioInputDevice(id: $0.uniqueID, name: $0.localizedName, manufacturer: "macOS", isDefault: $0.uniqueID == defaultUID)
        }
    }
    var setDefault: (String) throws -> Void = { uid in
        guard var deviceID = CoreAudioDevices.deviceID(forUID: uid) else {
            throw AudioDeviceError.inputDisconnected
        }
        var address = CoreAudioDevices.address(kAudioHardwarePropertyDefaultInputDevice)
        let status = AudioObjectSetPropertyData(
            CoreAudioDevices.systemObject, &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &deviceID
        )
        guard status == noErr else { throw AudioDeviceError.cannotSetSystemInput(status) }
    }
}

enum AudioDeviceError: LocalizedError {
    case virtualMicrophoneUnavailable
    case physicalInputUnavailable
    case inputDisconnected
    case cannotSetSystemInput(OSStatus)

    var errorDescription: String? {
        switch self {
        case .virtualMicrophoneUnavailable:
            return "ClearTone Virtual Microphone driver is not installed."
        case .physicalInputUnavailable:
            return "No physical microphone is available to restore."
        case .inputDisconnected:
            return "The microphone disconnected before macOS could switch inputs."
        case .cannotSetSystemInput(let status):
            return "Could not change the system microphone (Core Audio error \(status))."
        }
    }
}
