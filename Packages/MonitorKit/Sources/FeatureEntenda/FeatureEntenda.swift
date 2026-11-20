import DesignSystem
import Foundation
import Routing
import SwiftUI

/// O que o FeatureEntenda precisa que o App monte (o App implementa no `AppFactory`).
@MainActor
public protocol EntendaFactory {
    /// Raiz da aba Entenda.
    func makeEntenda(router: Router) -> EntendaView
}

/// Raiz da aba Entenda (placeholder desta entrega): título h1 + "Em construção".
public struct EntendaView: View {
    public init() {}

    public var body: some View {
        EmConstrucaoView(titulo: L10n.tr("entenda.titulo"), testID: "entenda_titulo")
            // Raiz da aba: o h1 do conteúdo faz o papel do título.
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Strings do FeatureEntenda, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
