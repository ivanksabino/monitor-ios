import Domain
import Foundation
import Routing

/// O que o FeatureFeed precisa que o App monte (o App implementa no `AppFactory`).
/// Preview e teste usam uma factory falsa.
@MainActor
public protocol FeedFactory {
    /// Raiz da aba Início: "Quem você segue".
    func makeFeed(router: Router) -> QuemVoceSegueView
}

/// Strings do FeatureFeed, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
