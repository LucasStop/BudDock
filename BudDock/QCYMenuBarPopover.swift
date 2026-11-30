import AppKit
import QCYKit
import SwiftUI

/// Popover da barra de menu (T13/T21): som do sistema sempre no topo; bateria L/R e ANC só com o fone conectado.
struct QCYMenuBarPopover: View {
    @Bindable var model: QCYViewModel
    @Bindable var soundModel: SoundModel
    let registry: DeviceRegistry
    let openMainWindow: () -> Void
    let quitApp: () -> Void

    static func showsHeadphonesSection(for phase: QCYViewModel.Phase) -> Bool {
        phase == .connected
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                QCYSoundSection(soundModel: soundModel)
                if Self.showsHeadphonesSection(for: model.phase) {
                    batteryGroup
                    banner
                    controlsGroup
                }
            }
            .padding(12)
            Divider()
            footer
        }
        .frame(width: 320)
    }

    // MARK: - Bateria do fone

    private var batteryGroup: some View {
        ForEach(registry.connected, id: \.deviceID) { device in
            batteryCard(for: device)
        }
    }

    private func batteryCard(for device: any BatteryReporting) -> some View {
        let isCharging = device.batteries.contains(where: \.isCharging)
        let badge: LocalizedStringKey = isCharging ? "charge.charging" : "qcy.badge.connected"
        let badgeColor: Color = isCharging
            ? Color(light: 0x2B6CB0, dark: 0x63B3ED)
            : BatteryLevel.normal.color

        return QCYGroup {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    // `.font` explícito: sem ele o símbolo `lb.*` não desenha no MenuBarExtra (LogiBattery, #77).
                    HeadphonesIcon(isConnected: true, size: 14)
                        .frame(width: 26, height: 26)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .accessibilityHidden(true)
                    Text(device.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(badge)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(badgeColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                Divider()
                HStack {
                    ForEach(Self.ringKinds(for: device.batteries), id: \.self) { kind in
                        QCYRing(
                            side: Self.label(for: kind),
                            component: device.batteries.first { $0.kind == kind },
                            phase: .connected
                        )
                    }
                }
                .padding(12)
            }
        }
    }

    /// Fone com lados mostra sempre L e R (anel vazio sem leitura, como antes); os demais, só o que reportam.
    /// ponytail: sem nenhuma leitura assume L/R, que é o único fone hoje; passa a vir do dispositivo na 3c.
    static func ringKinds(for components: [BatteryComponent]) -> [BatteryComponent.Kind] {
        let kinds = components.map(\.kind)
        guard kinds.isEmpty || kinds.contains(.left) || kinds.contains(.right) else { return kinds }
        return [.left, .right] + kinds.filter { $0 == .case }
    }

    private static func label(for kind: BatteryComponent.Kind) -> LocalizedStringKey {
        switch kind {
        case .left: "qcy.side.left"
        case .right: "qcy.side.right"
        case .case: "qcy.battery.case"
        case .single: "qcy.battery.single"
        }
    }

    // MARK: - Avisos

    @ViewBuilder
    private var banner: some View {
        if model.writeFailed {
            QCYBanner(
                tint: BatteryLevel.critical.color,
                title: "qcy.error.title",
                detail: "qcy.popover.error.detail",
                action: ("qcy.error.retry", { model.retryAfterFailure() })
            )
            .accessibilityAddTraits(.isModal)
        } else if model.pending != nil {
            QCYBanner(
                tint: Color(light: 0x2B6CB0, dark: 0x63B3ED),
                title: "qcy.pending.title",
                detail: "qcy.popover.pending.detail",
                spinner: true
            )
        } else if model.isReadOnly {
            QCYBanner(
                tint: Color(light: 0x2B6CB0, dark: 0x63B3ED),
                title: "qcy.readonly.title",
                detail: "qcy.readonly.detail"
            )
        }
    }

    // MARK: - Controles

    private var controlsGroup: some View {
        QCYGroup {
            QCYANCControlsView(model: model, layout: .popover)
                .disabled(model.areControlsDisabled)
                .opacity(model.areControlsDisabled && model.pending == nil ? 0.55 : 1)
        }
    }

    // MARK: - Rodapé

    private var footer: some View {
        HStack {
            Button(action: openMainWindow) {
                Text("qcy.menubar.open")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            Spacer()
            Button(action: quitApp) {
                Text("qcy.menubar.quit")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

#if DEBUG
#Preview("Sem fone") {
    let model = previewModel(.disconnected)
    QCYMenuBarPopover(
        model: model,
        soundModel: previewSoundModel(),
        registry: DeviceRegistry(devices: [model]),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Conectado") {
    let model = previewModel(.connected)
    QCYMenuBarPopover(
        model: model,
        soundModel: previewSoundModel(volume: 0.65, includeEarbuds: true),
        registry: DeviceRegistry(devices: [model]),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Mudo") {
    let model = previewModel(.disconnected)
    QCYMenuBarPopover(
        model: model,
        soundModel: previewSoundModel(isMuted: true),
        registry: DeviceRegistry(devices: [model]),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Somente leitura") {
    let model = previewModel(.connected, readOnly: true)
    QCYMenuBarPopover(
        model: model,
        soundModel: previewSoundModel(includeEarbuds: true),
        registry: DeviceRegistry(devices: [model]),
        openMainWindow: {},
        quitApp: {}
    )
}
#endif
