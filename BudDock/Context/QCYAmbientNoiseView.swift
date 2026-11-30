import QCYKit
import SwiftUI

/// Seção "ANC automático por ruído" da aba Ajustes (T19): mede o ruído do Mac e troca o submodo de ANC.
struct QCYAmbientNoiseGroup: View {
    @Bindable var preferences: PreferencesModel
    @Bindable var contextCoordinator: ContextRuleCoordinator

    private static let pickable: [QCYANCSubMode] = [.adaptive, .indoor, .commuting, .noisy]

    private var settings: AmbientNoiseSettings { preferences.ambientNoise }
    private var isOn: Bool { settings.enabled }

    private func update(_ change: (inout AmbientNoiseSettings) -> Void) {
        var next = settings
        change(&next)
        contextCoordinator.updateAmbient(next)
    }

    var body: some View {
        QCYGroup {
            VStack(spacing: 0) {
                toggleRow
                Divider()
                levelRow.dimmed(!isOn)
                Divider()
                bandsRows.dimmed(!isOn)
                Divider()
                tuningRows.dimmed(!isOn)
                Divider()
                pauseRow.dimmed(!isOn)
            }
        }
    }

    private var toggleRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                QCYLabel(title: "qcy.ambient.title", hint: "qcy.ambient.hint")
                Spacer(minLength: 8)
                Toggle("qcy.ambient.title", isOn: Binding(
                    get: { isOn },
                    set: { value in update { $0.enabled = value } }
                ))
                .labelsHidden()
                    .toggleStyle(.switch)
            }
            statusLine
        }
        .padding(12)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch contextCoordinator.ambientStatus {
        case .off:
            Text("qcy.ambient.status.off").font(.caption).foregroundStyle(.secondary)
        case .waiting:
            Text("qcy.ambient.status.waiting").font(.caption).foregroundStyle(.secondary)
        case .measuring:
            Text("qcy.ambient.status.measuring")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BatteryLevel.normal.color)
        case .pausedByCall:
            Text("qcy.ambient.status.paused").font(.caption).foregroundStyle(.secondary)
        case .denied:
            Text("qcy.ambient.status.denied").font(.caption).foregroundStyle(BatteryLevel.critical.color)
        }
    }

    private var levelRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("qcy.ambient.now")
                Spacer()
                if case .measuring(let band) = contextCoordinator.ambientStatus {
                    Text(Self.title(for: band)).font(.caption).foregroundStyle(.secondary)
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        Rectangle().fill(.green.opacity(0.35))
                        Rectangle().fill(.orange.opacity(0.35))
                        Rectangle().fill(.red.opacity(0.35))
                    }
                    .clipShape(Capsule())
                    if let level = contextCoordinator.ambientLevel {
                        // Escala visual de -80 a -20 dBFS.
                        let fraction = min(max((Double(level) + 80) / 60, 0), 1)
                        Rectangle()
                            .fill(.primary)
                            .frame(width: 3)
                            .offset(x: max(0, (proxy.size.width - 3) * fraction))
                    }
                }
            }
            .frame(height: 10)
            .accessibilityHidden(true)
        }
        .padding(12)
    }

    private var bandsRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            bandRow(.quiet, color: .green, keyPath: \.quiet)
            bandRow(.moderate, color: .orange, keyPath: \.moderate)
            bandRow(.loud, color: .red, keyPath: \.loud)
            Text("qcy.ambient.bands.hint").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
    }

    private func bandRow(
        _ band: AmbientBand,
        color: Color,
        keyPath: WritableKeyPath<AmbientNoiseSettings, AmbientTarget>
    ) -> some View {
        let target = settings[keyPath: keyPath]
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(Self.title(for: band))
            Spacer(minLength: 8)
            Picker(selection: Binding(
                get: { target.subMode },
                set: { sub in
                    update { $0[keyPath: keyPath] = AmbientTarget(subMode: sub, level: target.level) }
                }
            )) {
                ForEach(Self.pickable, id: \.self) { sub in Text(Self.title(for: sub)).tag(sub) }
            } label: { Text(Self.title(for: band)) }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            if target.subMode.hasDepthLevels {
                Picker(selection: Binding(
                    get: { Int(target.level) },
                    set: { level in
                        update {
                            $0[keyPath: keyPath] = AmbientTarget(subMode: target.subMode, level: UInt8(level))
                        }
                    }
                )) {
                    ForEach(1...3, id: \.self) { level in
                        Text(String(format: String(localized: "qcy.ambient.level"), level)).tag(level)
                    }
                } label: { Text("qcy.ambient.level") }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
    }

    private var tuningRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("qcy.ambient.sensitivity")
                Spacer()
                Text(Self.title(forSensitivity: settings.sensitivity))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(settings.sensitivity) },
                    set: { value in update { $0.sensitivity = Int(value) } }
                ),
                in: 1...3, step: 1
            )
            HStack {
                Text("qcy.ambient.cooldown")
                Spacer()
                Text(String(format: String(localized: "qcy.ambient.cooldown.value"), settings.cooldownSeconds))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(
                value: Binding(
                    get: { Double(settings.cooldownSeconds) },
                    set: { value in update { $0.cooldownSeconds = Int(value) } }
                ),
                in: 5...60, step: 5
            )
        }
        .padding(12)
    }

    private var pauseRow: some View {
        HStack(spacing: 12) {
            QCYLabel(title: "qcy.ambient.pause.title", hint: "qcy.ambient.pause.hint")
            Spacer(minLength: 8)
            Toggle("qcy.ambient.pause.title", isOn: Binding(
                get: { settings.pauseDuringCalls },
                set: { value in update { $0.pauseDuringCalls = value } }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(12)
    }

    private static func title(forSensitivity value: Int) -> LocalizedStringKey {
        switch value {
        case 1: "qcy.ambient.sensitivity.1"
        case 3: "qcy.ambient.sensitivity.3"
        default: "qcy.ambient.sensitivity.2"
        }
    }

    private static func title(for band: AmbientBand) -> LocalizedStringKey {
        switch band {
        case .quiet: "qcy.ambient.band.quiet"
        case .moderate: "qcy.ambient.band.moderate"
        case .loud: "qcy.ambient.band.loud"
        }
    }

    private static func title(for sub: QCYANCSubMode) -> LocalizedStringKey {
        switch sub {
        case .adaptive: "qcy.anc.submode.adaptive"
        case .indoor: "qcy.anc.submode.indoor"
        case .commuting: "qcy.anc.submode.commuting"
        case .noisy: "qcy.anc.submode.noisy"
        case .antiWind: "qcy.anc.submode.antiWind"
        }
    }
}
