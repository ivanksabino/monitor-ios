import Foundation
import Routing

/// O que o FeatureAjustes precisa que o App monte (o App implementa no `AppFactory`, com as dependências
/// concretas). A página de leitura do "Sobre" é a do Entenda: o `AppFactory` monta `Route.leitura` nas duas pilhas.
@MainActor
public protocol VoceFactory {
    /// Raiz da aba Você.
    func makeVoce(router: Router) -> VoceView
}

/// Strings do FeatureAjustes, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
