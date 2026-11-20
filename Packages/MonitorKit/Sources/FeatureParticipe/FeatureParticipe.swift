import DesignSystem
import Foundation
import Routing
import SwiftUI

/// O que o FeatureParticipe precisa que o App monte (o App implementa no `AppFactory`).
@MainActor
public protocol ParticipeFactory {
    /// Raiz da aba Participe.
    func makeParticipe(router: Router) -> ParticipeView
}

/// Raiz da aba Participe (placeholder desta entrega): título h1 + "Em construção".
public struct ParticipeView: View {
    public init() {}

    public var body: some View {
        EmConstrucaoView(titulo: L10n.tr("participe.titulo"), testID: "participe_titulo")
            // Raiz da aba: o h1 do conteúdo faz o papel do título.
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Strings do FeatureParticipe, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
