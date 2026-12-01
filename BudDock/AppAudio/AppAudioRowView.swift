import AppKit
import SwiftUI

/// Linha individual de um app na seção Apps (T23): ícone, nome, selo/botão de mudo, percentual e slider 0...200%.
struct AppAudioRowView: View {
    let app: AppAudioApp
    let setting: AppAudioSetting
    var isIdle = false
    let onGainChange: (Float) -> Void
    let onToggleMute: () -> Void

    private var isBoost: Bool {
        AppAudioSection.isBoost(gain: setting.gain, isMuted: setting.isMuted)
    }

    var body: some View {
        HStack(spacing: 8) {
            AppAudioIconView(bundleID: app.bundleID, name: app.name)

            VStack(alignment: .leading, spacing: 4) {
                topRow
                AppAudioGainSlider(
                    appName: app.name,
                    gain: setting.gain,
                    isMuted: setting.isMuted,
                    onChange: onGainChange
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .opacity(isIdle ? 0.55 : 1)
    }

    private var topRow: some View {
        HStack(spacing: 6) {
            Text(app.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if setting.isMuted {
                Text("apps.muted")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AppAudioSection.muteAccentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(AppAudioSection.muteAccentColor, lineWidth: 1)
                    )
                    .accessibilityHidden(true)
            }

            Spacer(minLength: 2)

            Button(action: onToggleMute) {
                Image(systemName: setting.isMuted ? "speaker.slash" : "speaker.wave.1")
                    .font(.system(size: 11))
                    .foregroundStyle(setting.isMuted ? AppAudioSection.muteAccentColor : .secondary)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                setting.isMuted ? Text("apps.unmute \(app.name)") : Text("apps.mute \(app.name)")
            )

            Text(AppAudioSection.formattedPercentage(gain: setting.gain, isMuted: setting.isMuted))
                .font(.system(size: 11, weight: isBoost ? .semibold : .regular))
                .foregroundStyle(isBoost ? AppAudioSection.boostColor : .secondary)
                .monospacedDigit()
                .frame(minWidth: 34, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Slider 0...200%

private struct AppAudioGainSlider: View {
    private static let knobDiameter: CGFloat = 12
    private static let trackHeight: CGFloat = 4
    private static let accessibilityStep: Float = 0.05

    let appName: String
    let gain: Float
    let isMuted: Bool
    let onChange: (Float) -> Void

    private var effectiveFraction: CGFloat {
        guard !isMuted, gain.isFinite else { return 0 }
        let clamped = min(max(gain, 0), AppAudioSetting.maxGain)
        return CGFloat(clamped / AppAudioSetting.maxGain)
    }

    var body: some View {
        GeometryReader { geometry in
            let radius = Self.knobDiameter / 2
            let travel = max(geometry.size.width - Self.knobDiameter, 1)
            let neutralX = radius + travel * 0.5
            let knobX = radius + travel * effectiveFraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: Self.trackHeight)

                if !isMuted && effectiveFraction > 0 {
                    fillSegments(knobX: knobX, neutralX: neutralX)
                }

                Rectangle()
                    .fill(.secondary.opacity(0.65))
                    .frame(width: 1, height: 10)
                    .offset(x: neutralX - 0.5)

                Circle()
                    .fill(Color.white)
                    .frame(width: Self.knobDiameter, height: Self.knobDiameter)
                    .overlay(Circle().stroke(Color.black.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .offset(x: knobX - radius)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = min(max((value.location.x - radius) / travel, 0), 1)
                        let rawGain = Float(ratio) * AppAudioSetting.maxGain
                        onChange(AppAudioSection.snappedGain(for: rawGain))
                    }
            )
        }
        .frame(height: 16)
        .opacity(isMuted ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appName)
        .accessibilityValue(AppAudioSection.formattedPercentage(gain: gain, isMuted: isMuted))
        .accessibilityAdjustableAction { direction in
            let base: Float = isMuted ? 0 : gain
            switch direction {
            case .increment:
                onChange(min(base + Self.accessibilityStep, AppAudioSetting.maxGain))
            case .decrement:
                onChange(max(base - Self.accessibilityStep, 0))
            @unknown default:
                break
            }
        }
    }

    @ViewBuilder
    private func fillSegments(knobX: CGFloat, neutralX: CGFloat) -> some View {
        let baseWidth = min(knobX, neutralX)
        let hasBoost = knobX > neutralX

        UnevenRoundedRectangle(
            topLeadingRadius: 2,
            bottomLeadingRadius: 2,
            bottomTrailingRadius: hasBoost ? 0 : 2,
            topTrailingRadius: hasBoost ? 0 : 2
        )
        .fill(Color.accentColor)
        .frame(width: max(baseWidth, 0), height: Self.trackHeight)

        if hasBoost {
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 2,
                topTrailingRadius: 2
            )
            .fill(AppAudioSection.boostColor)
            .frame(width: knobX - neutralX, height: Self.trackHeight)
            .offset(x: neutralX)
        }
    }
}

// MARK: - Ícone do app

private struct AppAudioIconView: View {
    private static let fallbackPalette: [Color] = [
        Color(light: 0x0A84FF, dark: 0x3B8BFF),
        Color(light: 0xFA2D48, dark: 0xFF4F64),
        Color(light: 0x34A853, dark: 0x34C77B),
        Color(light: 0xAF52DE, dark: 0xBF5AF2),
        Color(light: 0xFF9500, dark: 0xFF9F0A),
        Color(light: 0x00A896, dark: 0x32D4C0)
    ]

    let bundleID: String
    let name: String

    var body: some View {
        Group {
            if let icon = resolvedAppIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(fallbackColor)
                    .frame(width: 28, height: 28)
                    .overlay {
                        Text(AppAudioSection.fallbackInitial(for: name))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .accessibilityHidden(true)
    }

    private var resolvedAppIcon: NSImage? {
        guard !bundleID.isEmpty,
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: appURL.path)
    }

    private var fallbackColor: Color {
        let seed = bundleID.isEmpty ? name : bundleID
        let hash = seed.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let index = abs(hash) % Self.fallbackPalette.count
        return Self.fallbackPalette[index]
    }
}
