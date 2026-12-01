import AppKit
import CoreAudio
import Darwin
import Foundation

/// Descobre os apps emitindo áudio via CoreAudio e observa mudanças de lista e saída. Inerte até `startObserving(_:)`.
final class AppAudioDiscovery: AppAudioSource, @unchecked Sendable {
    private struct ListenerRegistration {
        let objectID: AudioObjectID
        let address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private let selfBundleID: String
    private let listenerQueue = DispatchQueue(label: "com.lucasstop.BudDock.app-audio-discovery")
    private let coalescer: AppAudioBurstCoalescer
    private let lock = NSLock()
    private var isObserving = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private var processListListener: ListenerRegistration?
    private var processListeners: [AudioObjectID: ListenerRegistration] = [:]

    init(
        selfBundleID: String = Bundle.main.bundleIdentifier ?? "com.lucasstop.BudDock",
        coalesceInterval: TimeInterval = 0.05
    ) {
        self.selfBundleID = selfBundleID
        self.coalescer = AppAudioBurstCoalescer(queue: listenerQueue, interval: coalesceInterval)
    }

    deinit { stopObserving() }

    func activeApps() -> [AppAudioApp] {
        let snapshots = Self.activeProcessSnapshots()
        guard !snapshots.isEmpty else { return [] }
        let context = Self.buildResolutionContext(for: snapshots, selfBundleID: selfBundleID)
        return AppAudioOwnerResolver.activeApps(from: snapshots, context: context)
    }

    func openApps() -> [AppAudioApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bundleID = app.bundleIdentifier,
                  bundleID != selfBundleID else { return nil }
            return AppAudioApp(bundleID: bundleID, name: app.localizedName ?? bundleID, processObjectIDs: [])
        }
    }

    func startObserving(_ onChange: @escaping @Sendable () -> Void) {
        stopObserving()
        lock.withLock { isObserving = true }
        coalescer.setHandler(onChange)
        let center = NSWorkspace.shared.notificationCenter
        let tokens = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            .map { name in
                center.addObserver(forName: name, object: nil, queue: nil) { [coalescer] _ in coalescer.trigger() }
            }
        lock.withLock { workspaceTokens = tokens }

        let listListener = addListener(objectID: Self.systemObjectID, address: Self.processListAddress) { [weak self] in
            self?.handleProcessListChange()
        }
        let newProcessListeners = makeProcessListeners(for: Self.allProcessObjectIDs())

        let adopted = lock.withLock { () -> Bool in
            guard isObserving else { return false }
            processListListener = listListener
            processListeners = newProcessListeners
            return true
        }
        if !adopted {
            let listeners = Array(newProcessListeners.values) + [listListener].compactMap { $0 }
            Self.removeListeners(listeners, queue: listenerQueue)
        }
    }

    func stopObserving() {
        coalescer.setHandler(nil)
        let oldTokens = lock.withLock { () -> [NSObjectProtocol] in
            defer { workspaceTokens = [] }
            return workspaceTokens
        }
        oldTokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        let oldListeners: [ListenerRegistration] = lock.withLock {
            let list = [processListListener].compactMap { $0 } + Array(processListeners.values)
            processListListener = nil
            processListeners = [:]
            isObserving = false
            return list
        }
        Self.removeListeners(oldListeners, queue: listenerQueue)
    }

    /// Callback do CoreAudio roda fora da main; criado `nonisolated` para não herdar `@MainActor` em Swift 6.
    nonisolated static func makeListenerBlock(
        _ action: @escaping @Sendable () -> Void
    ) -> AudioObjectPropertyListenerBlock {
        { _, _ in action() }
    }

    static func reconcileProcessIDs(
        current: Set<UInt32>,
        latest: Set<UInt32>
    ) -> (removed: Set<UInt32>, added: Set<UInt32>) {
        (removed: current.subtracting(latest), added: latest.subtracting(current))
    }

    private func handleProcessListChange() {
        guard let currentIDs: Set<UInt32> = lock.withLock({ isObserving ? Set(processListeners.keys) : nil }) else {
            return
        }
        let diff = Self.reconcileProcessIDs(current: currentIDs, latest: Set(Self.allProcessObjectIDs()))
        let addedListeners = makeProcessListeners(for: Array(diff.added))

        let (toRemove, shouldNotify): ([ListenerRegistration], Bool) = lock.withLock {
            guard isObserving else { return (Array(addedListeners.values), false) }
            var removed: [ListenerRegistration] = []
            for id in diff.removed {
                if let registration = processListeners.removeValue(forKey: id) {
                    removed.append(registration)
                }
            }
            for (id, registration) in addedListeners {
                if let previous = processListeners.updateValue(registration, forKey: id) {
                    removed.append(previous)
                }
            }
            return (removed, true)
        }

        Self.removeListeners(toRemove, queue: listenerQueue)
        if shouldNotify { coalescer.trigger() }
    }

    private func handleProcessOutputChange() {
        if lock.withLock({ isObserving }) {
            coalescer.trigger()
        }
    }

    private func makeProcessListeners(for objectIDs: [AudioObjectID]) -> [AudioObjectID: ListenerRegistration] {
        var registrations: [AudioObjectID: ListenerRegistration] = [:]
        for objectID in objectIDs where objectID != AudioObjectID(kAudioObjectUnknown) {
            var address = Self.isRunningOutputAddress
            guard AudioObjectHasProperty(objectID, &address) else { continue }
            if let registration = addListener(objectID: objectID, address: Self.isRunningOutputAddress) { [weak self] in
                self?.handleProcessOutputChange()
            } {
                registrations[objectID] = registration
            }
        }
        return registrations
    }

    private func addListener(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        action: @escaping @Sendable () -> Void
    ) -> ListenerRegistration? {
        var mutableAddress = address
        let block = Self.makeListenerBlock(action)
        guard AudioObjectAddPropertyListenerBlock(objectID, &mutableAddress, listenerQueue, block) == noErr else {
            return nil
        }
        return ListenerRegistration(objectID: objectID, address: address, block: block)
    }

    private static func removeListeners(_ registrations: [ListenerRegistration], queue: DispatchQueue) {
        for registration in registrations {
            var address = registration.address
            AudioObjectRemovePropertyListenerBlock(registration.objectID, &address, queue, registration.block)
        }
    }
}

private extension AppAudioDiscovery {
    static let systemObjectID = AudioObjectID(kAudioObjectSystemObject)
    static let processListAddress = globalAddress(kAudioHardwarePropertyProcessObjectList)
    static let pidAddress = globalAddress(kAudioProcessPropertyPID)
    static let bundleIDAddress = globalAddress(kAudioProcessPropertyBundleID)
    static let isRunningOutputAddress = globalAddress(kAudioProcessPropertyIsRunningOutput)

    static func globalAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    static func allProcessObjectIDs() -> [AudioObjectID] {
        var address = processListAddress
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObjectID, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objectIDs = Array(repeating: AudioObjectID(kAudioObjectUnknown), count: count)
        guard AudioObjectGetPropertyData(systemObjectID, &address, 0, nil, &size, &objectIDs) == noErr else {
            return []
        }
        return Array(objectIDs.prefix(min(count, Int(size) / MemoryLayout<AudioObjectID>.size)))
    }

    static func activeProcessSnapshots() -> [AppAudioProcessSnapshot] {
        allProcessObjectIDs().compactMap { objectID in
            guard isRunningOutput(objectID), let pid = processPID(objectID) else { return nil }
            return AppAudioProcessSnapshot(
                objectID: objectID,
                pid: pid,
                audioBundleID: processBundleID(objectID),
                isRunningOutput: true
            )
        }
    }

    static func isRunningOutput(_ objectID: AudioObjectID) -> Bool {
        var address = isRunningOutputAddress
        var raw: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &raw) == noErr && raw != 0
    }

    static func processPID(_ objectID: AudioObjectID) -> Int32? {
        var address = pidAddress
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &pid)
        return status == noErr && pid > 0 ? pid : nil
    }

    static func processBundleID(_ objectID: AudioObjectID) -> String? {
        var address = bundleIDAddress
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let cfString = value?.takeRetainedValue() else { return nil }
        let trimmed = (cfString as String).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func buildResolutionContext(
        for snapshots: [AppAudioProcessSnapshot],
        selfBundleID: String
    ) -> AppAudioResolutionContext {
        let runningApps = NSWorkspace.shared.runningApplications.map(makeRunningApp)
        var processRecords: [Int32: AppAudioProcessRecord] = [:]
        var bundleMetadataByPath: [String: AppAudioBundleMetadata] = [:]
        for snapshot in snapshots {
            collectProcessChain(
                startingAt: snapshot.pid,
                into: &processRecords,
                bundleMetadataByPath: &bundleMetadataByPath
            )
        }
        return AppAudioResolutionContext(
            selfBundleID: selfBundleID,
            runningApps: runningApps,
            processRecords: processRecords,
            bundleMetadataByPath: bundleMetadataByPath
        )
    }

    static func collectProcessChain(
        startingAt startPID: Int32,
        into records: inout [Int32: AppAudioProcessRecord],
        bundleMetadataByPath: inout [String: AppAudioBundleMetadata]
    ) {
        var currentPID: Int32? = startPID
        var depth = 0
        while let pid = currentPID, pid > 1, depth <= AppAudioOwnerResolver.maxAncestorDepth {
            if let existing = records[pid] {
                currentPID = existing.parentPID
                depth += 1
                continue
            }
            let bsd = processBSDInfo(pid)
            let path = processPath(pid)
            records[pid] = AppAudioProcessRecord(
                pid: pid,
                parentPID: bsd?.parentPID,
                processName: bsd?.name,
                executablePath: path
            )
            if let path,
               let outerPath = AppAudioOwnerResolver.outermostAppBundlePath(from: path),
               bundleMetadataByPath[outerPath] == nil,
               let metadata = readBundleMetadata(at: outerPath) {
                bundleMetadataByPath[outerPath] = metadata
            }
            currentPID = bsd?.parentPID
            depth += 1
        }
    }

    static func makeRunningApp(_ app: NSRunningApplication) -> AppAudioRunningApp {
        let policy: AppAudioRunningApp.ActivationPolicy
        switch app.activationPolicy {
        case .regular: policy = .regular
        case .accessory: policy = .accessory
        default: policy = .prohibited
        }
        return AppAudioRunningApp(
            pid: app.processIdentifier,
            bundleID: app.bundleIdentifier,
            localizedName: app.localizedName,
            bundlePath: app.bundleURL?.path,
            activationPolicy: policy
        )
    }

    static func processPath(_ pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        guard let path = String(bytes: bytes, encoding: .utf8), !path.isEmpty else { return nil }
        return path
    }

    static func processBSDInfo(_ pid: Int32) -> (parentPID: Int32, name: String?)? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let name = extractCString(from: info.pbi_name) ?? extractCString(from: info.pbi_comm)
        return (parentPID: Int32(info.pbi_ppid), name: name)
    }

    static func extractCString<T>(from tuple: T) -> String? {
        var copy = tuple
        let string = withUnsafeBytes(of: &copy) { rawBuffer in
            String(bytes: rawBuffer.prefix { $0 != 0 }, encoding: .utf8)
        }
        guard let string, !string.isEmpty else { return nil }
        return string
    }

    static func readBundleMetadata(at appPath: String) -> AppAudioBundleMetadata? {
        guard let bundle = Bundle(path: appPath), let bundleID = bundle.bundleIdentifier, !bundleID.isEmpty else {
            return nil
        }
        let displayName = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.localizedInfoDictionary?["CFBundleName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleName"] as? String)
        return AppAudioBundleMetadata(bundleID: bundleID, displayName: displayName)
    }
}
