import Foundation
import Observation
@testable import BudDock

struct AppAudioApplyCall: Equatable, Sendable {
    let setting: AppAudioSetting
    let app: AppAudioApp
}

/// Controlador falso para testes do `AppAudioModel` e UI sem tocar CoreAudio ou TCC.
@MainActor
@Observable
final class FakeAppAudioController: AppAudioControlling {
    var permission: AppAudioPermission
    var permissionOnApply: AppAudioPermission?

    private(set) var appliedCalls: [AppAudioApplyCall] = []
    private(set) var releasedBundleIDs: [String] = []
    private(set) var releaseAllCount = 0
    private(set) var cleanupOrphansCount = 0
    private(set) var activeTaps: [String: AppAudioSetting] = [:]

    init(permission: AppAudioPermission = .unknown) {
        self.permission = permission
    }

    func apply(_ setting: AppAudioSetting, to app: AppAudioApp) {
        appliedCalls.append(AppAudioApplyCall(setting: setting, app: app))
        if let permissionOnApply {
            permission = permissionOnApply
        }
        if setting.isNeutral || permission == .denied {
            activeTaps.removeValue(forKey: app.bundleID)
        } else {
            activeTaps[app.bundleID] = setting
        }
    }

    func release(bundleID: String) {
        releasedBundleIDs.append(bundleID)
        activeTaps.removeValue(forKey: bundleID)
    }

    func releaseAll() {
        releaseAllCount += 1
        activeTaps.removeAll()
    }

    func cleanupOrphans() {
        cleanupOrphansCount += 1
    }
}
