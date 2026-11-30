import SwiftUI

/// Aba Automação da janela principal (T20): regras de ANC por contexto (T16) e ANC automático por ruído (T19).
struct QCYAutomationView: View {
    @Bindable var model: QCYViewModel
    @Bindable var preferences: PreferencesModel
    @Bindable var contextCoordinator: ContextRuleCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            QCYStatusBanner(model: model)
            QCYSectionHeader("qcy.adjustments.section.contextRules")
            QCYContextRulesGroup(preferences: preferences, contextCoordinator: contextCoordinator)
            QCYSectionHeader("qcy.adjustments.section.ambient")
            QCYAmbientNoiseGroup(preferences: preferences, contextCoordinator: contextCoordinator)
        }
    }
}
