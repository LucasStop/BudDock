import AppKit
import QCYKit
import SwiftUI

/// Popover da barra de menu (T13/T21): som do sistema sempre no topo; bateria L/R e ANC só com o fone conectado.
struct QCYMenuBarPopover: View {
    @Bindable var model: QCYViewModel
    @Bindable var soundModel: SoundModel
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
        QCYGroup {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    // `.font` explícito: sem ele o símbolo `lb.*` não desenha no MenuBarExtra (LogiBattery, #77).
                    HeadphonesIcon(isConnected: true, size: 14)
                        .frame(width: 26, height: 26)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .accessibilityHidden(true)
                    Text("MeloBuds Pro")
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
                    QCYRing(side: "qcy.side.left", level: model.leftLevel, phase: model.phase)
                    QCYRing(side: "qcy.side.right", level: model.rightLevel, phase: model.phase)
                }
                .padding(12)
            }
        }
    }

    private var badge: LocalizedStringKey {
        model.isCharging ? "charge.charging" : "qcy.badge.connected"
    }

    private var badgeColor: Color {
        model.isCharging
            ? Color(light: 0x2B6CB0, dark: 0x63B3ED)
            : BatteryLevel.normal.color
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
    QCYMenuBarPopover(
        model: previewModel(.disconnected),
        soundModel: previewSoundModel(),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Conectado") {
    QCYMenuBarPopover(
        model: previewModel(.connected),
        soundModel: previewSoundModel(volume: 0.65, includeEarbuds: true),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Mudo") {
    QCYMenuBarPopover(
        model: previewModel(.disconnected),
        soundModel: previewSoundModel(isMuted: true),
        openMainWindow: {},
        quitApp: {}
    )
}
#Preview("Somente leitura") {
    QCYMenuBarPopover(
        model: previewModel(.connected, readOnly: true),
        soundModel: previewSoundModel(includeEarbuds: true),
        openMainWindow: {},
        quitApp: {}
    )
}
#endif
