import Foundation
import Observation

/// Modelo de volume e mudo por app.
/// Inerte até `start()` ser chamado; mantém ajustes salvos quando o app para de tocar, sem manter o tap aberto.
@MainActor
@Observable
final class AppAudioModel {
    private(set) var apps: [AppAudioApp] = []
    private(set) var ignoredApps: [AppAudioApp] = []
    /// Abertos que não estão tocando nem ignorados; o ajuste só é guardado e vale quando começarem a tocar.
    private(set) var openApps: [AppAudioApp] = []
    private(set) var ignoredBundleIDs: Set<String>
    private(set) var settings: [String: AppAudioSetting]
    private(set) var isExpanded: Bool

    /// Sincronizada em cada interação com o controlador para notificar `@Observable` mesmo se o controlador não for.
    private var lastSyncedPermission: AppAudioPermission

    var permission: AppAudioPermission {
        _ = lastSyncedPermission
        return controller.permission
    }

    var hasCustomSettings: Bool {
        settings.values.contains { !$0.isNeutral }
    }

    @ObservationIgnored private let source: any AppAudioSource
    @ObservationIgnored private let controller: any AppAudioControlling
    @ObservationIgnored private let store: AppAudioStore
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var lastActiveApps: [AppAudioApp] = []
    @ObservationIgnored private var activeTappedApps: [String: [UInt32]] = [:]

    init(
        source: any AppAudioSource,
        controller: any AppAudioControlling,
        store: AppAudioStore = AppAudioStore(),
        defaultIgnoredBundleIDs: Set<String> = AppAudioDefaults.defaultIgnoredBundleIDs
    ) {
        self.source = source
        self.controller = controller
        self.store = store
        self.lastSyncedPermission = controller.permission

        if let snapshot = store.load() {
            self.settings = snapshot.settings
            self.ignoredBundleIDs = snapshot.ignoredBundleIDs
            self.isExpanded = snapshot.isExpanded
        } else {
            self.settings = [:]
            self.ignoredBundleIDs = defaultIgnoredBundleIDs
            self.isExpanded = false
        }
    }

    deinit {
        source.stopObserving()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        controller.cleanupOrphans()
        source.startObserving { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        refresh()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        source.stopObserving()
        controller.releaseAll()
        activeTappedApps.removeAll()
        lastActiveApps = []
        apps = []
        ignoredApps = []
        openApps = []
        syncPermission()
    }

    func setting(for bundleID: String) -> AppAudioSetting {
        settings[bundleID] ?? AppAudioSetting()
    }

    func isIgnored(_ bundleID: String) -> Bool {
        ignoredBundleIDs.contains(bundleID)
    }

    func setGain(_ rawGain: Float, for bundleID: String) {
        guard !bundleID.isEmpty, !rawGain.isNaN, !ignoredBundleIDs.contains(bundleID) else { return }
        let clamped = min(max(rawGain, 0), AppAudioSetting.maxGain)
        let previous = setting(for: bundleID)
        let updated = AppAudioSetting(gain: clamped, isMuted: previous.isMuted)
        guard updated != previous else { return }

        storeSetting(updated, for: bundleID)
        applyIfActive(updated, bundleID: bundleID)
    }

    func toggleMute(for bundleID: String) {
        guard !bundleID.isEmpty, !ignoredBundleIDs.contains(bundleID) else { return }
        let previous = setting(for: bundleID)
        let updated = AppAudioSetting(gain: previous.gain, isMuted: !previous.isMuted)

        storeSetting(updated, for: bundleID)
        applyIfActive(updated, bundleID: bundleID)
    }

    func ignore(_ bundleID: String) {
        guard !bundleID.isEmpty, ignoredBundleIDs.insert(bundleID).inserted else { return }
        saveState()
        guard isStarted else { return }
        controller.release(bundleID: bundleID)
        activeTappedApps.removeValue(forKey: bundleID)
        partitionActiveApps()
        partitionOpenApps()
        syncPermission()
    }

    func unignore(_ bundleID: String) {
        guard ignoredBundleIDs.remove(bundleID) != nil else { return }
        saveState()
        guard isStarted else { return }
        partitionActiveApps()
        partitionOpenApps()
        syncTapsWithActiveApps()
    }

    func restoreAll() {
        settings.removeAll()
        saveState()
        guard isStarted else { return }
        controller.releaseAll()
        activeTappedApps.removeAll()
        syncPermission()
    }

    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        saveState()
    }

    func toggleExpanded() {
        setExpanded(!isExpanded)
    }

    private func refresh() {
        guard isStarted else { return }
        lastActiveApps = source.activeApps()
        partitionActiveApps()
        partitionOpenApps()
        syncTapsWithActiveApps()
    }

    private func partitionActiveApps() {
        let nextApps = lastActiveApps.filter { !ignoredBundleIDs.contains($0.bundleID) }
        let nextIgnoredApps = lastActiveApps.filter { ignoredBundleIDs.contains($0.bundleID) }
        if apps != nextApps { apps = nextApps }
        if ignoredApps != nextIgnoredApps { ignoredApps = nextIgnoredApps }
    }

    private func partitionOpenApps() {
        let playing = Set(lastActiveApps.map(\.bundleID))
        let next = source.openApps()
            .filter { !playing.contains($0.bundleID) && !ignoredBundleIDs.contains($0.bundleID) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if openApps != next { openApps = next }
    }

    private func syncTapsWithActiveApps() {
        var activeByBundleID: [String: AppAudioApp] = [:]
        for app in apps {
            activeByBundleID[app.bundleID] = app
        }

        for bundleID in activeTappedApps.keys.sorted() where activeByBundleID[bundleID] == nil {
            controller.release(bundleID: bundleID)
            activeTappedApps.removeValue(forKey: bundleID)
        }

        for app in apps {
            guard let saved = settings[app.bundleID], !saved.isNeutral else { continue }
            if activeTappedApps[app.bundleID] != app.processObjectIDs {
                applyToController(saved, app: app)
            }
        }

        syncPermission()
    }

    private func storeSetting(_ setting: AppAudioSetting, for bundleID: String) {
        if setting.isNeutral {
            settings.removeValue(forKey: bundleID)
        } else {
            settings[bundleID] = setting
        }
        saveState()
    }

    private func applyIfActive(_ setting: AppAudioSetting, bundleID: String) {
        guard isStarted, let app = apps.first(where: { $0.bundleID == bundleID }) else { return }
        applyToController(setting, app: app)
    }

    private func applyToController(_ setting: AppAudioSetting, app: AppAudioApp) {
        controller.apply(setting, to: app)
        syncPermission()
        if setting.isNeutral || controller.permission == .denied {
            activeTappedApps.removeValue(forKey: app.bundleID)
        } else {
            activeTappedApps[app.bundleID] = app.processObjectIDs
        }
    }

    private func syncPermission() {
        let current = controller.permission
        if lastSyncedPermission != current {
            lastSyncedPermission = current
        }
    }

    private func saveState() {
        store.save(
            AppAudioStateSnapshot(
                settings: settings,
                ignoredBundleIDs: ignoredBundleIDs,
                isExpanded: isExpanded
            )
        )
    }
}
