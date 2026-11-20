import Foundation
import Observation

/// Estado de navegação da casca: a aba selecionada e um `Router` por aba (cada um com a sua pilha).
///
/// É aqui que o deep link é aplicado: seleciona a aba do link e troca a pilha **daquela** aba,
/// sem mexer nas outras.
@MainActor @Observable
public final class AppNavigation {
    public var selectedTab: AppTab
    public let routers: [AppTab: Router]

    public init(selectedTab: AppTab = .inicio) {
        self.selectedTab = selectedTab
        routers = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, Router()) })
    }

    /// Router da aba (existe um para cada caso de `AppTab`).
    public func router(for tab: AppTab) -> Router {
        guard let router = routers[tab] else {
            preconditionFailure("sem Router para a aba \(tab)")   // invariável: o init cria um por caso
        }
        return router
    }

    /// Troca a aba selecionada (a pilha de cada aba fica como estava).
    ///
    /// Não há "tocar de novo na aba aberta volta ao topo" aqui: o `TabView(selection:)` não chama o setter
    /// quando o valor não muda, então esse caminho nunca seria exercitado pela UI.
    public func select(_ tab: AppTab) {
        selectedTab = tab
    }

    /// Aplica um deep link já interpretado.
    public func open(_ link: DeepLink) {
        selectedTab = link.tab
        let router = router(for: link.tab)
        router.dismissSheet()
        router.replace(with: link.stack)
    }

    /// Interpreta e aplica `monitorcidadao://…`. Devolve `false` (e não muda nada) se a URL não é um link do app.
    @discardableResult
    public func open(url: URL) -> Bool {
        guard let link = DeepLink(url: url) else { return false }
        open(link)
        return true
    }
}
