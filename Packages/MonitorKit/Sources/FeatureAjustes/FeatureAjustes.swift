import DesignSystem
import Foundation
import Routing
import SwiftUI

/// O que o FeatureAjustes precisa que o App monte (o App implementa no `AppFactory`).
@MainActor
public protocol VoceFactory {
    /// Raiz da aba Você.
    func makeVoce(router: Router) -> VoceView
}

/// Raiz da aba Você (placeholder desta entrega): título h1 + "Em construção".
public struct VoceView: View {
    public init() {}

    public var body: some View {
        EmConstrucaoView(titulo: L10n.tr("voce.titulo"), testID: "voce_titulo")
            // Raiz da aba: o h1 do conteúdo faz o papel do título.
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Strings do FeatureAjustes, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
