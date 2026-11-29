import SwiftUI

/// Cabeçalho de seção das abas Automação e Ajustes (T16, T20).
struct QCYSectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .tracking(0.4)
            .padding(.horizontal, 4)
            .padding(.bottom, -6)
    }
}
