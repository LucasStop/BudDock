import SwiftUI

/// Barra de abas segmentada própria (DESIGN.md): o `Picker` nativo do macOS não estica até a largura da janela.
struct QCYTabBar: View {
    @Binding var selection: QCYTab
    /// Com um JBL tocando a janela só tem Status e Ajustes: as demais abas são do QCY.
    var tabs: [QCYTab] = QCYTab.allCases

    private static let labels: [(QCYTab, LocalizedStringKey)] = [
        (.status, "qcy.tab.status"),
        (.sound, "qcy.tab.sound"),
        (.touch, "qcy.tab.touch"),
        (.automation, "qcy.tab.automation"),
        (.adjustments, "qcy.tab.adjustments")
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.labels.filter { tabs.contains($0.0) }, id: \.0) { tab, label in
                let isSelected = selection == tab

                Button {
                    selection = tab
                } label: {
                    Text(label)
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
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("qcy.tabs.label")
        .padding(2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
