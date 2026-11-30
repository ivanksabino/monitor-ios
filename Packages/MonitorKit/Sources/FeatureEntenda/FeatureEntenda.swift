import Foundation
import Routing

/// O que o FeatureEntenda precisa que o App monte (o App implementa no `AppFactory`, com as dependências
/// concretas). Preview e teste usam uma factory falsa.
@MainActor
public protocol EntendaFactory {
    /// Raiz da aba Entenda.
    func makeEntenda(router: Router) -> EntendaView
    /// Página de leitura "Para saber mais", empilhada por `Route.leitura(id:)`.
    func makeLeitura(id: String, router: Router) -> LeituraView
}

/// Strings do FeatureEntenda, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
