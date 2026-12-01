import CoreAudio
import Foundation

/// Apaga aggregates e taps `BudDock-Tap-*` que uma sessão anterior deixou para trás (ex.: kill -9 no meio do tap).
enum OrphanedTapCleanup {
    static func run() {
        for device in objectIDs(kAudioHardwarePropertyDevices)
        where TapNaming.isOwned(CoreAudioRead.string(device, kAudioObjectPropertyName)) {
            _ = AudioHardwareDestroyAggregateDevice(device)
        }
        if #available(macOS 14.2, *) {
            for tap in objectIDs(kAudioHardwarePropertyTapList)
            where TapNaming.isOwned(CoreAudioRead.string(tap, kAudioObjectPropertyName)) {
                _ = AudioHardwareDestroyProcessTap(tap)
            }
        }
    }

    private static func objectIDs(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: AudioObjectID(kAudioObjectUnknown), count: count)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}
