import AppKit
import QCYKit
import SwiftUI

/// Popover da barra de menu (T13/T21/T22): som do sistema sempre no topo; um cartão por fone conectado, aberto só o
/// que toca (os demais recolhidos, abrem ao clicar); o ANC pertence ao cartão do QCY.
struct QCYMenuBarPopover: View {
    @Bindable var model: QCYViewModel
    @Bindable var soundModel: SoundModel
    let registry: DeviceRegistry
    var appAudioModel: AppAudioModel?
    let openMainWindow: () -> Void
    let quitApp: () -> Void
    @State private var expanded: Set<String> = []
    @AppStorage("popover.tab") private var storedTab = PopoverTab.sound.rawValue

    static func showsHeadphonesSection(connectedCount: Int) -> Bool {
        connectedCount > 0
    }

    private var hasHeadphones: Bool {
        Self.showsHeadphonesSection(connectedCount: registry.connected.count)
    }

    private var tab: Binding<PopoverTab> {
        Binding(
            get: { PopoverTab.resolved(stored: storedTab, hasHeadphones: hasHeadphones) },
            set: { storedTab = $0.rawValue }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                PopoverTabBar(selection: tab, hasHeadphones: hasHeadphones)
                switch tab.wrappedValue {
                case .sound:
                    QCYSoundSection(soundModel: soundModel)
                case .apps:
                    if let appAudioModel {
                        AppAudioSection(model: appAudioModel, isCollapsible: false)
                    }
                case .headphones:
                    batteryGroup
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
        let playingID = registry.playingConnected(outputName: soundModel.defaultOutputName)?.deviceID
        return ForEach(registry.connected, id: \.deviceID) { device in
            let isPlaying = device.deviceID == playingID
            let isOpen = isPlaying || expanded.contains(device.deviceID)
            batteryCard(for: device, isPlaying: isPlaying, isOpen: isOpen)
            if isOpen, device.deviceID == model.deviceID, model.phase == .connected {
                banner
                controlsGroup
            }
        }
    }

    private func toggle(_ deviceID: String) {
        if expanded.contains(deviceID) { expanded.remove(deviceID) } else { expanded.insert(deviceID) }
    }

    private func batteryCard(for device: any BatteryReporting, isPlaying: Bool, isOpen: Bool) -> some View {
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
                    trailing(for: device, isPlaying: isPlaying, isOpen: isOpen, badge: badge, badgeColor: badgeColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .onTapGesture { if !isPlaying { toggle(device.deviceID) } }
                .accessibilityAddTraits(isPlaying ? [] : .isButton)
                if isOpen {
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
    }

    @ViewBuilder
    private func trailing(
        for device: any BatteryReporting,
        isPlaying: Bool,
        isOpen: Bool,
        badge: LocalizedStringKey,
        badgeColor: Color
    ) -> some View {
        if isPlaying {
            Text("device.playing")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .overlay(Capsule().stroke(Color.accentColor, lineWidth: 1))
        } else if isOpen {
            Text(badge).font(.caption.weight(.medium)).foregroundStyle(badgeColor)
        } else {
            Text(BatteryLabel.text(for: device.batteries))
                .font(.caption).monospacedDigit()
                .foregroundStyle(.secondary)
        }
        if !isPlaying {
            Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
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
