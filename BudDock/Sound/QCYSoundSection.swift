import AppKit
import SwiftUI

/// Seção de som do sistema no popover da barra de menu (T21): volume contínuo, mudo, saídas de áudio e atalho
/// para os Ajustes de Som do macOS.
struct QCYSoundSection: View {
    static let scrollThreshold = 6
    static let maxOutputListHeight: CGFloat = 202

    private static let soundSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.Sound-Settings.extension"
    )

    @Bindable var soundModel: SoundModel
    var openSoundSettings: @MainActor () -> Void = QCYSoundSection.defaultOpenSoundSettings

    var body: some View {
        QCYGroup {
            VStack(alignment: .leading, spacing: 10) {
                volumeBlock
                Divider()
                outputsBlock
                Divider()
                settingsRow
            }
            .padding(12)
        }
    }

    // MARK: - Volume

    private var volumeBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("qcy.sound.system.title")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                volumeValueText
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 8) {
                muteButton
                Slider(value: volumeBinding, in: 0...1) {
                    Text("qcy.sound.system.volume")
                }
                .labelsHidden()
                .opacity(soundModel.isMuted && soundModel.canSetVolume ? 0.55 : 1)
                Image(systemName: "speaker.wave.3")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            .dimmed(!soundModel.canSetVolume)

            if !soundModel.canSetVolume {
                Text("qcy.sound.system.noVolumeControl")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var volumeValueText: some View {
        if !soundModel.canSetVolume {
            Text("qcy.sound.system.unavailable")
        } else if soundModel.isMuted {
            Text("qcy.sound.system.muted")
        } else {
            Text("\(Self.volumePercentage(for: soundModel.volume))%")
        }
    }

    private var muteButton: some View {
        Button {
            soundModel.toggleMute()
        } label: {
            Image(systemName: soundModel.isMuted ? "speaker.slash" : "speaker.wave.1")
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .frame(width: 24, height: 24)
                .background(
                    soundModel.isMuted ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(soundModel.isMuted ? "qcy.sound.system.unmute" : "qcy.sound.system.mute")
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: {
                guard soundModel.canSetVolume, !soundModel.isMuted else { return 0 }
                return Double(min(max(soundModel.volume, 0), 1))
            },
            set: { newValue in
                let volume = Float(newValue)
                if soundModel.isMuted && volume > 0 {
                    soundModel.toggleMute()
                }
                soundModel.setVolume(volume)
            }
        )
    }

    // MARK: - Saídas

    private var outputsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("qcy.sound.system.output")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if soundModel.outputs.count > Self.scrollThreshold {
                    Text("qcy.sound.system.outputCount \(soundModel.outputs.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if soundModel.outputs.isEmpty {
                Text("qcy.sound.system.noOutputs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if Self.usesScrollContainer(outputCount: soundModel.outputs.count) {
                ScrollView(.vertical, showsIndicators: true) {
                    outputRows
                }
                .frame(height: Self.maxOutputListHeight)
            } else {
                outputRows
            }
        }
    }

    private var outputRows: some View {
        VStack(spacing: 2) {
            ForEach(soundModel.outputs) { output in
                outputRow(output)
            }
        }
    }

    private func outputRow(_ output: AudioOutput) -> some View {
        let isSelected = output.id == soundModel.defaultOutputID
        return Button {
            soundModel.select(output)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark" : Self.transportSymbolName(for: output.transport))
                    .font(.system(size: isSelected ? 11 : 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                        in: Circle()
                    )
                    .accessibilityHidden(true)

                Text(output.name)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Atalho de Ajustes

    private var settingsRow: some View {
        Button(action: openSoundSettings) {
            HStack {
                Text("qcy.sound.system.settings")
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Regras puras

    static func volumePercentage(for volume: Float) -> Int {
        guard !volume.isNaN else { return 0 }
        return Int((min(max(volume, 0), 1) * 100).rounded())
    }

    static func usesScrollContainer(outputCount: Int) -> Bool {
        outputCount >= scrollThreshold
    }

    static func transportSymbolName(for transport: AudioOutput.Transport) -> String {
        switch transport {
        case .builtIn: "laptopcomputer"
        case .bluetooth: "headphones"
        case .displayPort, .hdmi: "display"
        case .airPlay: "airplayaudio"
        case .usb: "cable.connector"
        case .other: "speaker.wave.2"
        }
    }

    static func defaultOpenSoundSettings() {
        guard let url = soundSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}

#if DEBUG
#Preview("Normal") {
    QCYSoundSection(soundModel: previewSoundModel(), openSoundSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Mudo") {
    QCYSoundSection(soundModel: previewSoundModel(isMuted: true), openSoundSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Lista longa") {
    QCYSoundSection(soundModel: previewSoundModel(longList: true), openSoundSettings: {})
        .padding(12)
        .frame(width: 320)
}

#Preview("Sem controle de volume") {
    QCYSoundSection(soundModel: previewSoundModel(canSetVolume: false), openSoundSettings: {})
        .padding(12)
        .frame(width: 320)
}
#endif
