import Foundation

struct AppAudioProcessSnapshot: Equatable, Sendable {
    let objectID: UInt32
    let pid: Int32
    let audioBundleID: String?
    let isRunningOutput: Bool
}

struct AppAudioRunningApp: Equatable, Sendable {
    enum ActivationPolicy: Equatable, Sendable {
        case regular
        case accessory
        case prohibited
    }

    let pid: Int32
    let bundleID: String?
    let localizedName: String?
    let bundlePath: String?
    let activationPolicy: ActivationPolicy
}

struct AppAudioBundleMetadata: Equatable, Sendable {
    let bundleID: String
    let displayName: String?
}

struct AppAudioProcessRecord: Equatable, Sendable {
    let pid: Int32
    let parentPID: Int32?
    let processName: String?
    let executablePath: String?
}

struct AppAudioResolvedOwner: Equatable, Sendable {
    let bundleID: String
    let name: String
}

struct AppAudioResolutionContext: Sendable {
    let selfBundleID: String
    let runningApps: [AppAudioRunningApp]
    let processRecords: [Int32: AppAudioProcessRecord]
    let bundleMetadataByPath: [String: AppAudioBundleMetadata]
}

/// Lógica pura de resolução de dono, filtragem e agrupamento dos processos de áudio, isolada do CoreAudio.
enum AppAudioOwnerResolver {
    static let safariBundleID = "com.apple.Safari"
    static let webKitGPUBundleID = "com.apple.WebKit.GPU"
    static let maxAncestorDepth = 16

    private static let shellProcessNames: Set<String> = [
        "sh", "bash", "zsh", "fish", "csh", "tcsh", "ksh", "dash", "nu", "pwsh", "tmux", "screen", "login"
    ]

    private static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm"
    ]

    private static let helperMarkers = [
        "helper", ".xpc", ".renderer", ".gpu", ".plugin", ".service", ".agent"
    ]

    static func activeApps(
        from snapshots: [AppAudioProcessSnapshot],
        context: AppAudioResolutionContext
    ) -> [AppAudioApp] {
        let lookup = Lookup(runningApps: context.runningApps)
        var groupedIDs: [String: Set<UInt32>] = [:]
        var namesByBundleID: [String: String] = [:]

        for snapshot in snapshots where snapshot.isRunningOutput {
            guard let owner = resolveOwner(for: snapshot, lookup: lookup, context: context),
                  owner.bundleID != context.selfBundleID else {
                continue
            }
            groupedIDs[owner.bundleID, default: []].insert(snapshot.objectID)
            if namesByBundleID[owner.bundleID] == nil {
                namesByBundleID[owner.bundleID] = owner.name
            }
        }

        return groupedIDs
            .map { bundleID, objectIDs in
                AppAudioApp(
                    bundleID: bundleID,
                    name: namesByBundleID[bundleID] ?? bundleID,
                    processObjectIDs: objectIDs.sorted()
                )
            }
            .sorted { lhs, rhs in
                let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                return comparison != .orderedSame ? comparison == .orderedAscending : lhs.bundleID < rhs.bundleID
            }
    }

    static func resolveOwner(
        for process: AppAudioProcessSnapshot,
        context: AppAudioResolutionContext
    ) -> AppAudioResolvedOwner? {
        resolveOwner(for: process, lookup: Lookup(runningApps: context.runningApps), context: context)
    }

    /// Extrai o bundle `.app` mais externo do caminho executável (ex.: `Google Chrome.app` para um Helper aninhado).
    /// Caminhos que passam antes por `.framework` ou `.xpc` pertencem a serviços do sistema, não a um app.
    static func outermostAppBundlePath(from executablePath: String) -> String? {
        guard !executablePath.isEmpty else { return nil }
        var prefix: [String] = []
        for component in (executablePath as NSString).pathComponents {
            prefix.append(component)
            if component.hasSuffix(".framework") || component.hasSuffix(".xpc") {
                return nil
            }
            if component.hasSuffix(".app"), component.count > 4 {
                return NSString.path(withComponents: prefix)
            }
        }
        return nil
    }
}

private extension AppAudioOwnerResolver {
    struct Lookup {
        let runningByPID: [Int32: AppAudioRunningApp]
        let runningByBundleID: [String: AppAudioRunningApp]

        init(runningApps: [AppAudioRunningApp]) {
            var byPID: [Int32: AppAudioRunningApp] = [:]
            var byBundleID: [String: AppAudioRunningApp] = [:]
            for app in runningApps {
                if byPID[app.pid] == nil {
                    byPID[app.pid] = app
                }
                guard let bundleID = AppAudioOwnerResolver.normalized(app.bundleID) else { continue }
                if let existing = byBundleID[bundleID] {
                    if Self.priority(of: app.activationPolicy) > Self.priority(of: existing.activationPolicy) {
                        byBundleID[bundleID] = app
                    }
                } else {
                    byBundleID[bundleID] = app
                }
            }
            self.runningByPID = byPID
            self.runningByBundleID = byBundleID
        }

        private static func priority(of policy: AppAudioRunningApp.ActivationPolicy) -> Int {
            switch policy {
            case .regular: return 2
            case .accessory: return 1
            case .prohibited: return 0
            }
        }
    }

    static func resolveOwner(
        for process: AppAudioProcessSnapshot,
        lookup: Lookup,
        context: AppAudioResolutionContext
    ) -> AppAudioResolvedOwner? {
        guard process.objectID != 0, process.pid > 0 else { return nil }

        let directApp = lookup.runningByPID[process.pid]
        let record = context.processRecords[process.pid]
        let effectiveBundleID = normalized(process.audioBundleID) ?? normalized(directApp?.bundleID)

        // Safari emite áudio pelo XPC `com.apple.WebKit.GPU` (ppid 1, fora de Safari.app), e
        // `CATapDescription.bundleIDs` não atravessa esse processo nem no macOS 26+, então o `AppAudioApp`
        // do Safari precisa incluir seu `AudioObjectID`. Limitações sem API privada
        // (`responsibility_get_pid_responsible_for_pid`): com Safari fechado, áudio de outro app via
        // WKWebView fica de fora; com Safari aberto, outro app via WKWebView simultâneo divide o processo.
        if isWebKitGPU(bundleID: effectiveBundleID, executablePath: record?.executablePath) {
            return resolveSafariWebKitGPU(lookup: lookup)
        }

        if let directApp,
           directApp.activationPolicy == .regular,
           let bundleID = normalized(directApp.bundleID) {
            let name = displayName(
                for: bundleID,
                preferredName: directApp.localizedName,
                bundlePath: directApp.bundlePath,
                lookup: lookup
            )
            return AppAudioResolvedOwner(bundleID: bundleID, name: name)
        }

        if let outerOwner = resolveViaOutermostBundle(
            process: process,
            record: record,
            lookup: lookup,
            context: context
        ) {
            return outerOwner
        }

        if let ancestorOwner = resolveViaAncestor(
            childBundleID: effectiveBundleID,
            startPID: process.pid,
            lookup: lookup,
            context: context
        ) {
            return ancestorOwner
        }

        if let directApp,
           directApp.activationPolicy == .accessory,
           let bundleID = normalized(directApp.bundleID),
           let bundlePath = directApp.bundlePath,
           bundlePath.hasSuffix(".app"),
           !looksLikeHelperBundleID(bundleID) {
            let name = displayName(
                for: bundleID,
                preferredName: directApp.localizedName,
                bundlePath: bundlePath,
                lookup: lookup
            )
            return AppAudioResolvedOwner(bundleID: bundleID, name: name)
        }

        return nil
    }

    static func resolveSafariWebKitGPU(lookup: Lookup) -> AppAudioResolvedOwner? {
        guard let safari = lookup.runningByBundleID[safariBundleID] else { return nil }
        let name = displayName(
            for: safariBundleID,
            preferredName: safari.localizedName ?? "Safari",
            bundlePath: safari.bundlePath,
            lookup: lookup
        )
        return AppAudioResolvedOwner(bundleID: safariBundleID, name: name)
    }

    static func resolveViaOutermostBundle(
        process: AppAudioProcessSnapshot,
        record: AppAudioProcessRecord?,
        lookup: Lookup,
        context: AppAudioResolutionContext
    ) -> AppAudioResolvedOwner? {
        guard let executablePath = record?.executablePath,
              let outerPath = outermostAppBundlePath(from: executablePath),
              let metadata = context.bundleMetadataByPath[outerPath],
              let outerBundleID = normalized(metadata.bundleID) else {
            return nil
        }

        if looksLikeHelperBundleID(outerBundleID),
           let ancestorOwner = resolveViaAncestor(
               childBundleID: outerBundleID,
               startPID: process.pid,
               lookup: lookup,
               context: context
           ) {
            return ancestorOwner
        }

        let name = displayName(
            for: outerBundleID,
            preferredName: metadata.displayName,
            bundlePath: outerPath,
            lookup: lookup
        )
        return AppAudioResolvedOwner(bundleID: outerBundleID, name: name)
    }

    static func resolveViaAncestor(
        childBundleID: String?,
        startPID: Int32,
        lookup: Lookup,
        context: AppAudioResolutionContext
    ) -> AppAudioResolvedOwner? {
        guard let childBundleID = normalized(childBundleID) else { return nil }

        var visited: Set<Int32> = [startPID]
        var currentPID = context.processRecords[startPID]?.parentPID

        while let pid = currentPID, pid > 1, !visited.contains(pid), visited.count <= maxAncestorDepth {
            visited.insert(pid)
            let record = context.processRecords[pid]

            // Processos filhos de shell (zsh, bash, etc.) são CLIs de usuário e nunca devem herdar o app terminal.
            if isShellProcess(record?.processName) {
                return nil
            }

            if let ancestorApp = lookup.runningByPID[pid],
               ancestorApp.activationPolicy == .regular,
               let ancBundleID = normalized(ancestorApp.bundleID) {
                if terminalBundleIDs.contains(ancBundleID) {
                    guard childBundleID.hasPrefix(ancBundleID + ".") else { return nil }
                } else if !isHelper(childBundleID: childBundleID, of: ancBundleID) {
                    currentPID = record?.parentPID
                    continue
                }
                let name = displayName(
                    for: ancBundleID,
                    preferredName: ancestorApp.localizedName,
                    bundlePath: ancestorApp.bundlePath,
                    lookup: lookup
                )
                return AppAudioResolvedOwner(bundleID: ancBundleID, name: name)
            }

            currentPID = record?.parentPID
        }

        return nil
    }

    static func isWebKitGPU(bundleID: String?, executablePath: String?) -> Bool {
        bundleID == webKitGPUBundleID || executablePath?.contains("\(webKitGPUBundleID).xpc") == true
    }

    static func isShellProcess(_ processName: String?) -> Bool {
        guard let raw = normalized(processName) else { return false }
        let trimmed = raw.hasPrefix("-") ? String(raw.dropFirst()) : raw
        return shellProcessNames.contains(trimmed.lowercased())
    }

    static func isHelper(childBundleID: String, of ownerBundleID: String) -> Bool {
        childBundleID == ownerBundleID
            || childBundleID.hasPrefix(ownerBundleID + ".")
            || looksLikeHelperBundleID(childBundleID)
    }

    static func looksLikeHelperBundleID(_ bundleID: String) -> Bool {
        let lower = bundleID.lowercased()
        return helperMarkers.contains { lower.contains($0) }
    }

    static func displayName(
        for bundleID: String,
        preferredName: String?,
        bundlePath: String?,
        lookup: Lookup
    ) -> String {
        if let runningName = normalized(lookup.runningByBundleID[bundleID]?.localizedName) {
            return runningName
        }
        if let preferred = normalized(preferredName) {
            return preferred
        }
        if let bundlePath {
            let stem = URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
            if let validStem = normalized(stem) {
                return validStem
            }
        }
        return bundleID
    }

    static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
