import QCYKit
import SwiftUI

/// Bloco de cancelamento de ruído (T17 na janela e T18 no popover): seletor principal (ANC / Normal / Transparência),
/// os 5 submodos de ANC medidos em `0x17`, intensidade (1–3) nos submodos elegíveis e controles de Transparência.
struct QCYANCControlsView: View {
    enum Layout { case window, popover }

    @Bindable var model: QCYViewModel
    var layout: Layout = .window

    var body: some View {
        VStack(alignment: .leading, spacing: layout == .window ? 10 : 8) {
            if layout == .window {
                QCYLabel(
                    title: "qcy.anc.title",
                    hint: model.pending?.isNoiseControl == true ? "qcy.pending.short" : "qcy.anc.hint"
                )
            } else {
                Text("qcy.anc.title")
                    .font(.system(size: 12, weight: .medium))
            }
            QCYANCSelector(selection: model.ancSelection) { choice in
                model.select(choice)
            }
            if model.ancSelection == .anc {
                ancSubModeSection
            } else if model.ancSelection == .transparency {
                transparencySection
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    // MARK: - Submodos de ANC

    private var ancSubModeSection: some View {
        VStack(alignment: .leading, spacing: layout == .window ? 10 : 8) {
            Divider()
            QCYANCSubModeSelector(selection: model.ancSubMode, scrollable: layout == .popover) { subMode in
                model.choose(ancSubMode: subMode)
            }
            if let subMode = model.ancSubMode {
                if subMode.hasDepthLevels {
                    QCYANCDepthSlider(
                        level: model.ancLevel ?? 3,
                        isDisabled: model.areControlsDisabled,
                        onCommit: { model.setANCLevel($0) }
                    )
                } else {
                    Text(subMode == .adaptive ? "qcy.anc.submode.adaptive.hint" : "qcy.anc.submode.antiWind.hint")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Controles de Transparência

    private var transparencySection: some View {
        VStack(alignment: .leading, spacing: layout == .window ? 10 : 8) {
            Divider()
            QCYTransparencyLevelSlider(
                level: model.transparencyLevel,
                isVocalBoostOn: model.isVocalBoostOn,
                isDisabled: model.areControlsDisabled || !model.isTransparencyLevelAvailable,
                onCommit: { model.setTransparencyLevel($0) }
            )
            HStack {
                if layout == .window {
                    QCYLabel(title: "qcy.sound.vocal.title", hint: "qcy.sound.vocal.hint")
                } else {
                    Text("qcy.sound.vocal.title")
                        .font(.system(size: 12, weight: .medium))
                }
                Spacer()
                Toggle(
                    "qcy.sound.vocal.title",
                    isOn: Binding(get: { model.isVocalBoostOn }, set: { model.setVocalBoost($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(layout == .popover ? .small : .regular)
            }
        }
    }
}

// MARK: - Seletor dos 5 submodos de ANC

struct QCYANCSubModeSelector: View {
    private static let items: [(QCYANCSubMode, LocalizedStringKey)] = [
        (.adaptive, "qcy.anc.submode.adaptive"),
        (.indoor, "qcy.anc.submode.indoor"),
        (.commuting, "qcy.anc.submode.commuting"),
        (.noisy, "qcy.anc.submode.noisy"),
        (.antiWind, "qcy.anc.submode.antiWind")
    ]

    let selection: QCYANCSubMode?
    var scrollable = false
    let onSelect: (QCYANCSubMode) -> Void

    var body: some View {
        Group {
            if scrollable {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Self.items, id: \.0) { subMode, label in
                                subModeButton(subMode, label: label, fixedWidth: 82)
                                    .id(subMode)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .onAppear {
                        if let selection {
                            proxy.scrollTo(selection, anchor: .center)
                        }
                    }
                    .onChange(of: selection) { _, newValue in
                        if let newValue {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo(newValue, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 4) {
                    ForEach(Self.items, id: \.0) { subMode, label in
                        subModeButton(subMode, label: label, fixedWidth: nil)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("qcy.anc.submode.label")
    }

    private func subModeButton(
        _ subMode: QCYANCSubMode,
        label: LocalizedStringKey,
        fixedWidth: CGFloat?
    ) -> some View {
        let isSelected = selection == subMode
        return Button {
            onSelect(subMode)
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: fixedWidth)
                .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .background(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: 1
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Slider de intensidade de ANC (1–3)

struct QCYANCDepthSlider: View {
    let level: UInt8
    let isDisabled: Bool
    let onCommit: (UInt8) -> Void

    @State private var draft: Double
    @State private var isDragging = false

    init(level: UInt8, isDisabled: Bool, onCommit: @escaping (UInt8) -> Void) {
        self.level = level
        self.isDisabled = isDisabled
        self.onCommit = onCommit
        _draft = State(initialValue: Double(min(max(level, 1), 3)))
    }

    private var displayedLevel: UInt8 {
        UInt8(min(max(draft.rounded(), 1), 3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("qcy.anc.depth.title")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text(Self.labelKey(for: displayedLevel))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                Text("qcy.anc.depth.low")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $draft, in: 1...3, step: 1) {
                    Text("qcy.anc.depth.title")
                } onEditingChanged: { editing in
                    isDragging = editing
                    if !editing {
                        onCommit(displayedLevel)
                    }
                }
                .labelsHidden()
                .disabled(isDisabled)
                Text("qcy.anc.depth.high")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: level) { _, newValue in
            if !isDragging {
                draft = Double(min(max(newValue, 1), 3))
            }
        }
    }

    static func labelKey(for level: UInt8) -> LocalizedStringKey {
        switch min(max(level, 1), 3) {
        case 1: "qcy.anc.depth.value.1"
        case 2: "qcy.anc.depth.value.2"
        default: "qcy.anc.depth.value.3"
        }
    }
}

// MARK: - Slider de nível de transparência (1–6)

struct QCYTransparencyLevelSlider: View {
    let level: UInt8
    let isVocalBoostOn: Bool
    let isDisabled: Bool
    let onCommit: (UInt8) -> Void

    @State private var draft: Double
    @State private var isDragging = false

    init(level: UInt8, isVocalBoostOn: Bool, isDisabled: Bool, onCommit: @escaping (UInt8) -> Void) {
        self.level = level
        self.isVocalBoostOn = isVocalBoostOn
        self.isDisabled = isDisabled
        self.onCommit = onCommit
        _draft = State(initialValue: Double(min(max(level, 1), 6)))
    }

    private var displayedLevel: UInt8 {
        UInt8(min(max(draft.rounded(), 1), 6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("qcy.anc.transparency.level.title")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                if isVocalBoostOn {
                    Text("qcy.anc.transparency.level.fixed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("qcy.anc.transparency.level.value \(Int(displayedLevel))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                Text("1")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Slider(value: $draft, in: 1...6, step: 1) {
                    Text("qcy.anc.transparency.level.title")
                } onEditingChanged: { editing in
                    isDragging = editing
                    if !editing {
                        onCommit(displayedLevel)
                    }
                }
                .labelsHidden()
                .disabled(isDisabled)
                Text("6")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .opacity(isVocalBoostOn ? 0.5 : 1)
        .onChange(of: level) { _, newValue in
            if !isDragging {
                draft = Double(min(max(newValue, 1), 6))
            }
        }
    }
}
