import Foundation

/// Strings do DesignSystem, no String Catalog do pacote (`Resources/Localizable.xcstrings`, base pt-BR).
/// Nenhum texto visível ou de acessibilidade fica escrito no código das views (a11y-nativo §16).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale.ptBR)
    }
}

extension Locale {
    /// Locale base do app.
    public static let ptBR = Locale(identifier: "pt_BR")
}
