import SwiftUI

/// Janela com um JBL tocando (T22): Status com anéis de esquerdo, direito e estojo e Ajustes do app.
/// As abas Som, Toques e Automação são do QCY e ficam escondidas até existir controle para o JBL.
struct JBLWindowView: View {
    let device: JBLDevice
    @Bindable var model: QCYViewModel
    @Bindable var preferences: PreferencesModel
    @Bindable var contextCoordinator: ContextRuleCoordinator
    @State private var selectedTab: QCYTab = .status

    var body: some View {
        VStack(spacing: 12) {
            QCYTabBar(selection: $selectedTab, tabs: [.status, .adjustments])
            switch selectedTab {
            case .adjustments:
                QCYAdjustmentsView(model: model, preferences: preferences, contextCoordinator: contextCoordinator)
            default:
                header
                batteryGroup
                if !device.isConnected { waitingBanner }
                detailsGroup
            }
        }
        .padding(16)
        .frame(width: 468)
    }

    private var header: some View {
        HStack(spacing: 12) {
            HeadphonesIcon(isConnected: device.isConnected, size: 22)
                .frame(width: 44, height: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.displayName).font(.headline)
                Text(device.isConnected ? "jbl.status.source" : "jbl.status.searching")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(device.isConnected ? "qcy.badge.connected" : "qcy.badge.reading")
                .font(.caption.weight(.medium))
                .foregroundStyle(device.isConnected ? BatteryLevel.normal.color : .secondary)
        }
        .padding(.horizontal, 4)
    }

    private var batteryGroup: some View {
        QCYGroup {
            VStack(spacing: 8) {
                HStack {
                    ForEach(Self.kinds, id: \.self) { kind in
                        QCYRing(
                            side: Self.label(for: kind),
                            component: device.batteries.first { $0.kind == kind },
                            phase: .connected
                        )
                    }
                }
                footer
            }
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let updated = device.lastReadingAt, device.isConnected {
            Text("jbl.foot.updated \(Text(updated, style: .relative))")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text("qcy.foot.none").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var waitingBanner: some View {
        QCYBanner(
            tint: Color(light: 0x2B6CB0, dark: 0x63B3ED),
            title: "jbl.waiting.title",
            detail: "jbl.waiting.detail"
        )
    }

    private var detailsGroup: some View {
        QCYGroup {
            HStack {
                Text("jbl.details.source")
                Spacer()
                Text("jbl.details.source.value").foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    static let kinds: [BatteryComponent.Kind] = [.left, .right, .case]

    private static func label(for kind: BatteryComponent.Kind) -> LocalizedStringKey {
        switch kind {
        case .left: "qcy.side.left"
        case .right: "qcy.side.right"
        case .case: "qcy.battery.case"
        case .single: "qcy.battery.single"
        }
    }
}

/// Escolhe o que a janela mostra: o JBL que toca (ou que já toca e ainda não leu) ou o QCY, como antes.
struct MainWindowView: View {
    let registry: DeviceRegistry
    let soundModel: SoundModel
    @Bindable var model: QCYViewModel
    @Bindable var preferences: PreferencesModel
    @Bindable var macroStore: MacroStore
    @Bindable var contextCoordinator: ContextRuleCoordinator

    var body: some View {
        let output = soundModel.defaultOutputName
        let device = registry.primary(playingOutputName: output) ?? registry.playing(outputName: output)
        if let jbl = device as? JBLDevice {
            JBLWindowView(device: jbl, model: model, preferences: preferences, contextCoordinator: contextCoordinator)
        } else {
            QCYView(
                model: model,
                preferences: preferences,
                macroStore: macroStore,
                contextCoordinator: contextCoordinator
            )
        }
    }
}
