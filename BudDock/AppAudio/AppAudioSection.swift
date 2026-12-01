import AppKit
import SwiftUI

/// Seção de volume e mudo por app no popover da barra de menu (T23).
struct AppAudioSection: View {
    static let audioCaptureSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
    )
    static let boostColor = Color(light: 0xC77700, dark: 0xE0A030)
    static let muteAccentColor = Color(light: 0xD9342B, dark: 0xFF5F57)

    @Bindable var model: AppAudioModel
    /// No popover em abas (T24) a seção ocupa a aba inteira: sempre aberta, sem chevron.
    var isCollapsible = true
    var openAudioCaptureSettings: @MainActor () -> Void = AppAudioSection.defaultOpenAudioCaptureSettings

    private var showsRestoreAll: Bool {
        isOpen && model.permission != .denied && model.hasCustomSettings
    }

    var body: some View {
        QCYGroup {
            VStack(spacing: 0) {
                header
                if isOpen {
                    Divider()
                    expandedContent
                }
            }
        }
    }

    // MARK: - Cabeçalho

    private var isOpen: Bool { !isCollapsible || model.isExpanded }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                if isCollapsible { model.toggleExpanded() }
            } label: {
                HStack {
                    Text("apps.title")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isExpanded ? "apps.collapse" : "apps.expand")
            .accessibilityAddTraits(.isHeader)

            if showsRestoreAll {
                Button {
                    model.restoreAll()
                } label: {
                    Text("apps.restoreAll")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("apps.restoreAll")
            }

            if isCollapsible {
            Button {
                model.toggleExpanded()
            } label: {
                Image(systemName: model.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Conteúdo expandido

    @ViewBuilder
    private var expandedContent: some View {
        if model.permission == .denied {
            permissionDeniedBanner
        } else {
            if model.apps.isEmpty && model.openApps.isEmpty {
                Text("apps.empty")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 14)
            } else {
                appList
            }

            if !model.ignoredApps.isEmpty {
                Divider()
                ignoredRow
            }
        }
    }

    @ViewBuilder
    private var appList: some View {
        let list = VStack(spacing: 0) {
            if !model.apps.isEmpty {
                groupHeader("apps.group.playing", live: true)
                ForEach(model.apps) { row($0, isIdle: false) }
            }
            if !model.openApps.isEmpty {
                groupHeader("apps.group.open", live: false)
                ForEach(model.openApps) { row($0, isIdle: true) }
            }
        }
        .padding(.vertical, 4)
        if let height = Self.scrollHeight(rowCount: model.apps.count + model.openApps.count) {
            // Altura fixa: o popover dimensiona pelo conteúdo e um ScrollView só com `maxHeight` colapsa a zero.
            ScrollView { list }.frame(height: height)
        } else {
            list
        }
    }

    private func groupHeader(_ key: LocalizedStringKey, live: Bool) -> some View {
        HStack(spacing: 5) {
            if live { Circle().fill(Color.green).frame(width: 6, height: 6) }
            Text(key)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func row(_ app: AppAudioApp, isIdle: Bool) -> some View {
        AppAudioRowView(
            app: app,
            setting: model.setting(for: app.bundleID),
            isIdle: isIdle,
            onGainChange: { updateGain($0, for: app.bundleID) },
            onToggleMute: { model.toggleMute(for: app.bundleID) }
        )
    }

    static let maxRowsBeforeScroll = 6
    static let listScrollHeight: CGFloat = 330

    /// `nil` quando a lista cabe sem rolar.
    static func scrollHeight(rowCount: Int) -> CGFloat? {
        rowCount > maxRowsBeforeScroll ? listScrollHeight : nil
    }

    private var permissionDeniedBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("apps.permission.title")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)

            Text("apps.permission.detail")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: openAudioCaptureSettings) {
                Text("apps.permission.openSettings")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .accessibilityLabel("apps.permission.openSettings")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .padding(.leading, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Self.boostColor)
                .frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(10)
        .accessibilityElement(children: .contain)
    }

    private var ignoredRow: some View {
        let names = Self.ignoredSummaryNames(for: model.ignoredApps)
        let label = Text("apps.ignored.label").fontWeight(.semibold).foregroundStyle(.primary)
        let detail = Text("apps.ignored.detail \(names)")
        return Text("\(label) \(detail)")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }

    private func updateGain(_ newGain: Float, for bundleID: String) {
        if model.setting(for: bundleID).isMuted && newGain > 0 {
            model.toggleMute(for: bundleID)
        }
        model.setGain(newGain, for: bundleID)
    }

    // MARK: - Regras puras

    static func isVisible(playingCount: Int, permission: AppAudioPermission) -> Bool {
        playingCount > 0 || permission == .denied
    }

    static func gainPercentage(for gain: Float, isMuted: Bool = false) -> Int {
        guard !isMuted, gain.isFinite else { return 0 }
        let clamped = min(max(gain, 0), AppAudioSetting.maxGain)
        return Int((clamped * 100).rounded())
    }

    static func formattedPercentage(gain: Float, isMuted: Bool) -> String {
        "\(gainPercentage(for: gain, isMuted: isMuted))%"
    }

    static func isBoost(gain: Float, isMuted: Bool) -> Bool {
        !isMuted && gainPercentage(for: gain, isMuted: false) > 100
    }

    static func snappedGain(for rawGain: Float, snapTolerance: Float = 0.02) -> Float {
        guard rawGain.isFinite else { return 0 }
        let clamped = min(max(rawGain, 0), AppAudioSetting.maxGain)
        if abs(clamped - 1) <= snapTolerance {
            return 1
        }
        return clamped
    }

    static func fallbackInitial(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    static func ignoredSummaryNames(for apps: [AppAudioApp]) -> String {
        apps.map(\.name).joined(separator: ", ")
    }

    static func defaultOpenAudioCaptureSettings() {
        guard let url = audioCaptureSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}

#if DEBUG
#Preview("Apps tocando") {
    AppAudioSection(model: previewAppAudioModel(.playing), openAudioCaptureSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Permissão negada") {
    AppAudioSection(model: previewAppAudioModel(.permissionDenied), openAudioCaptureSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Nenhum app tocando") {
    AppAudioSection(model: previewAppAudioModel(.empty), openAudioCaptureSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Recolhido") {
    AppAudioSection(model: previewAppAudioModel(.collapsed), openAudioCaptureSettings: {})
        .padding(12)
        .frame(width: 320)
}
#endif
