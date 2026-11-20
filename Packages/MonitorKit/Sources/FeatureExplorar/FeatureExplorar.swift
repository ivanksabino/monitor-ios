import DesignSystem
import Foundation
import Routing
import SwiftUI

/// O que o FeatureExplorar precisa que o App monte (o App implementa no `AppFactory`).
@MainActor
public protocol ExplorarFactory {
    /// Raiz da aba Explorar.
    func makeExplorar(router: Router) -> ExplorarView
}

/// Raiz da aba Explorar (placeholder desta entrega): título h1 + "Em construção".
public struct ExplorarView: View {
    public init() {}

    public var body: some View {
        EmConstrucaoView(titulo: L10n.tr("explorar.titulo"), testID: "explorar_titulo")
            // Raiz da aba: o h1 do conteúdo faz o papel do título.
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Strings do FeatureExplorar, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
