import SwiftUI

/// Abas do popover da barra de menu (T24): Som, Apps e Fones.
enum PopoverTab: String, CaseIterable {
    case sound, apps, headphones

    var label: LocalizedStringKey {
        switch self {
        case .sound: "popover.tab.sound"
        case .apps: "popover.tab.apps"
        case .headphones: "popover.tab.headphones"
        }
    }

    /// A aba guardada pode não existir mais (fone desconectado, valor antigo): cai em Som.
    static func resolved(stored: String, hasHeadphones: Bool) -> PopoverTab {
        guard let tab = PopoverTab(rawValue: stored), tab != .headphones || hasHeadphones else { return .sound }
        return tab
    }
}

/// Barra segmentada própria, no mesmo desenho do `QCYTabBar` da janela (DESIGN.md).
struct PopoverTabBar: View {
    @Binding var selection: PopoverTab
    let hasHeadphones: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PopoverTab.allCases, id: \.self) { tab in
                let isSelected = selection == tab
                let isEnabled = tab != .headphones || hasHeadphones
                Button {
                    selection = tab
                } label: {
                    Text(tab.label)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.4)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
