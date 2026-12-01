import Foundation

/// Estado persistido de volume por app: apenas bundle IDs, ganhos, mudo e estado da seção (sem dados pessoais).
struct AppAudioStateSnapshot: Equatable, Codable, Sendable {
    var settings: [String: AppAudioSetting]
    var ignoredBundleIDs: Set<String>
    var isExpanded: Bool
}

/// Persistência em `UserDefaults` (injetável para suíte isolada em testes) dos ajustes de volume por app.
@MainActor
final class AppAudioStore {
    static let storageKey = "appAudio.state"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppAudioStateSnapshot? {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode(AppAudioStateSnapshot.self, from: data) else {
            return nil
        }

        var sanitizedSettings: [String: AppAudioSetting] = [:]
        for (bundleID, rawSetting) in decoded.settings where !bundleID.isEmpty {
            let clampedGain = rawSetting.gain.isFinite
                ? min(max(rawSetting.gain, 0), AppAudioSetting.maxGain)
                : 1
            let sanitized = AppAudioSetting(gain: clampedGain, isMuted: rawSetting.isMuted)
            if !sanitized.isNeutral {
                sanitizedSettings[bundleID] = sanitized
            }
        }

        let sanitizedIgnored = Set(decoded.ignoredBundleIDs.filter { !$0.isEmpty })
        return AppAudioStateSnapshot(
            settings: sanitizedSettings,
            ignoredBundleIDs: sanitizedIgnored,
            isExpanded: decoded.isExpanded
        )
    }

    func save(_ snapshot: AppAudioStateSnapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
