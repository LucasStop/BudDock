import AudioToolbox
import CoreAudio
import Foundation

/// Saída de áudio do macOS exposta pelo CoreAudio.
struct AudioOutput: Identifiable, Equatable, Sendable {
    enum Transport: Equatable, Sendable {
        case builtIn
        case bluetooth
        case displayPort
        case hdmi
        case airPlay
        case usb
        case other

        init(coreAudioTransport: UInt32) {
            switch coreAudioTransport {
            case kAudioDeviceTransportTypeBuiltIn:
                self = .builtIn
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
                self = .bluetooth
            case kAudioDeviceTransportTypeDisplayPort:
                self = .displayPort
            case kAudioDeviceTransportTypeHDMI:
                self = .hdmi
            case kAudioDeviceTransportTypeAirPlay:
                self = .airPlay
            case kAudioDeviceTransportTypeUSB:
                self = .usb
            default:
                self = .other
            }
        }
    }

    let id: UInt32
    let name: String
    let transport: Transport
    let canSetVolume: Bool
}

enum AudioOutputError: Error, Equatable, Sendable {
    case unsupported
    case coreAudio(OSStatus)
}

/// Acesso às saídas de áudio do sistema, atrás de protocolo para os testes trocarem o CoreAudio por um fake.
protocol AudioOutputControlling: Sendable {
    func outputs() -> [AudioOutput]
    func defaultOutputID() -> UInt32?
    func setDefaultOutput(_ id: UInt32) throws
    func volume(of id: UInt32) -> Float?
    func setVolume(_ volume: Float, of id: UInt32) throws
    func isMuted(_ id: UInt32) -> Bool?
    func setMuted(_ muted: Bool, of id: UInt32) throws
    func startObserving(_ onChange: @escaping @Sendable () -> Void)
    func stopObserving()
}

/// Implementação real sobre CoreAudio/AudioToolbox. Inerte até `startObserving(_:)` ser chamado.
final class SystemAudioOutputs: AudioOutputControlling, @unchecked Sendable {
    private struct ListenerRegistration {
        let objectID: AudioObjectID
        let address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private let listenerQueue = DispatchQueue(label: "com.lucasstop.QCYBattery.audio-outputs")
    private let lock = NSLock()
    private var isObserving = false
    private var onChange: (@Sendable () -> Void)?
    private var systemListeners: [ListenerRegistration] = []
    private var deviceListeners: [ListenerRegistration] = []

    deinit {
        stopObserving()
    }

    func outputs() -> [AudioOutput] {
        Self.allDeviceIDs().compactMap { deviceID in
            guard Self.hasOutputStreams(deviceID), let name = Self.deviceName(deviceID) else {
                return nil
            }
            return AudioOutput(
                id: deviceID,
                name: name,
                transport: Self.transportType(deviceID),
                canSetVolume: Self.isPropertySettable(deviceID, address: Self.virtualMainVolumeAddress)
            )
        }
    }

    func defaultOutputID() -> UInt32? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = Self.defaultOutputAddress
        let status = AudioObjectGetPropertyData(Self.systemObjectID, &address, 0, nil, &size, &deviceID)
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    func setDefaultOutput(_ id: UInt32) throws {
        var deviceID = AudioDeviceID(id)
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = Self.defaultOutputAddress
        let status = AudioObjectSetPropertyData(Self.systemObjectID, &address, 0, nil, size, &deviceID)
        guard status == noErr else { throw AudioOutputError.coreAudio(status) }
    }

    func volume(of id: UInt32) -> Float? {
        guard Self.isPropertySettable(id, address: Self.virtualMainVolumeAddress) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = Self.virtualMainVolumeAddress
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        guard status == noErr else { return nil }
        return value
    }

    func setVolume(_ volume: Float, of id: UInt32) throws {
        guard Self.isPropertySettable(id, address: Self.virtualMainVolumeAddress) else {
            throw AudioOutputError.unsupported
        }
        var value = Float32(volume)
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = Self.virtualMainVolumeAddress
        let status = AudioObjectSetPropertyData(id, &address, 0, nil, size, &value)
        guard status == noErr else { throw AudioOutputError.coreAudio(status) }
    }

    func isMuted(_ id: UInt32) -> Bool? {
        var address = Self.muteAddress
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &muted)
        guard status == noErr else { return nil }
        return muted != 0
    }

    func setMuted(_ muted: Bool, of id: UInt32) throws {
        guard Self.isPropertySettable(id, address: Self.muteAddress) else {
            throw AudioOutputError.unsupported
        }
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = Self.muteAddress
        let status = AudioObjectSetPropertyData(id, &address, 0, nil, size, &value)
        guard status == noErr else { throw AudioOutputError.coreAudio(status) }
    }

    func startObserving(_ onChange: @escaping @Sendable () -> Void) {
        stopObserving()

        lock.lock()
        isObserving = true
        self.onChange = onChange
        lock.unlock()

        let newSystemListeners = makeSystemListeners()
        let newDeviceListeners = makeDefaultDeviceListeners()

        lock.lock()
        if isObserving {
            systemListeners = newSystemListeners
            deviceListeners = newDeviceListeners
            lock.unlock()
        } else {
            lock.unlock()
            Self.removeListeners(newDeviceListeners, queue: listenerQueue)
            Self.removeListeners(newSystemListeners, queue: listenerQueue)
        }
    }

    func stopObserving() {
        lock.lock()
        let oldSystem = systemListeners
        let oldDevice = deviceListeners
        systemListeners = []
        deviceListeners = []
        isObserving = false
        onChange = nil
        lock.unlock()

        Self.removeListeners(oldDevice, queue: listenerQueue)
        Self.removeListeners(oldSystem, queue: listenerQueue)
    }

    /// O callback do CoreAudio roda fora da main; criado em contexto `nonisolated` para não herdar `@MainActor`.
    nonisolated static func makeListenerBlock(
        _ action: @escaping @Sendable () -> Void
    ) -> AudioObjectPropertyListenerBlock {
        { _, _ in
            action()
        }
    }

    private func makeSystemListeners() -> [ListenerRegistration] {
        [Self.devicesAddress, Self.defaultOutputAddress].compactMap { address in
            addListener(objectID: Self.systemObjectID, address: address) { [weak self] in
                self?.handleSystemPropertyChange()
            }
        }
    }

    private func makeDefaultDeviceListeners() -> [ListenerRegistration] {
        guard let deviceID = defaultOutputID() else { return [] }
        return [Self.virtualMainVolumeAddress, Self.muteAddress].compactMap { address in
            var mutableAddress = address
            guard AudioObjectHasProperty(deviceID, &mutableAddress) else { return nil }
            return addListener(objectID: deviceID, address: address) { [weak self] in
                self?.handleDevicePropertyChange()
            }
        }
    }

    private func addListener(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        action: @escaping @Sendable () -> Void
    ) -> ListenerRegistration? {
        var mutableAddress = address
        let block = Self.makeListenerBlock(action)
        let status = AudioObjectAddPropertyListenerBlock(objectID, &mutableAddress, listenerQueue, block)
        guard status == noErr else { return nil }
        return ListenerRegistration(objectID: objectID, address: address, block: block)
    }

    private static func removeListeners(_ registrations: [ListenerRegistration], queue: DispatchQueue) {
        for registration in registrations {
            var address = registration.address
            AudioObjectRemovePropertyListenerBlock(registration.objectID, &address, queue, registration.block)
        }
    }

    private func handleSystemPropertyChange() {
        lock.lock()
        guard isObserving else {
            lock.unlock()
            return
        }
        let oldDeviceListeners = deviceListeners
        deviceListeners = []
        let handler = onChange
        lock.unlock()

        Self.removeListeners(oldDeviceListeners, queue: listenerQueue)
        let newDeviceListeners = makeDefaultDeviceListeners()

        lock.lock()
        if isObserving {
            deviceListeners = newDeviceListeners
            lock.unlock()
        } else {
            lock.unlock()
            Self.removeListeners(newDeviceListeners, queue: listenerQueue)
            return
        }

        handler?()
    }

    private func handleDevicePropertyChange() {
        lock.lock()
        let handler = isObserving ? onChange : nil
        lock.unlock()
        handler?()
    }
}

private extension SystemAudioOutputs {
    static let systemObjectID = AudioObjectID(kAudioObjectSystemObject)

    static let devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    static let defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    static let outputStreamsAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreams,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static let nameAddress = AudioObjectPropertyAddress(
        mSelector: kAudioObjectPropertyName,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    static let transportAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyTransportType,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    static let virtualMainVolumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static func allDeviceIDs() -> [AudioDeviceID] {
        var address = devicesAddress
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObjectID, &address, 0, nil, &size) == noErr,
              size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = Array(repeating: AudioDeviceID(kAudioObjectUnknown), count: count)
        let status = AudioObjectGetPropertyData(systemObjectID, &address, 0, nil, &size, &deviceIDs)
        guard status == noErr else { return [] }
        return deviceIDs
    }

    static func hasOutputStreams(_ deviceID: AudioObjectID) -> Bool {
        var address = outputStreamsAddress
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        return status == noErr && size >= UInt32(MemoryLayout<AudioStreamID>.size)
    }

    static func deviceName(_ deviceID: AudioObjectID) -> String? {
        var address = nameAddress
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let cfName = name?.takeRetainedValue() else { return nil }
        return cfName as String
    }

    static func transportType(_ deviceID: AudioObjectID) -> AudioOutput.Transport {
        var address = transportAddress
        var raw: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &raw)
        guard status == noErr else { return .other }
        return AudioOutput.Transport(coreAudioTransport: raw)
    }

    static func isPropertySettable(
        _ deviceID: AudioObjectID,
        address: AudioObjectPropertyAddress
    ) -> Bool {
        var mutableAddress = address
        guard AudioObjectHasProperty(deviceID, &mutableAddress) else { return false }
        var isSettable: DarwinBoolean = false
        let status = AudioObjectIsPropertySettable(deviceID, &mutableAddress, &isSettable)
        return status == noErr && isSettable.boolValue
    }
}
