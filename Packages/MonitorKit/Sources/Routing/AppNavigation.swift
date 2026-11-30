import Domain
import Foundation
import Observation

/// Estado de navegação da casca: a aba selecionada e um `Router` por aba (cada um com a sua pilha).
///
/// É aqui que o deep link é aplicado: seleciona a aba do link e troca a pilha **daquela** aba,
/// sem mexer nas outras.
@MainActor @Observable
public final class AppNavigation {
    public var selectedTab: Tab
    public let routers: [Tab: Router]
    /// Esfera pedida por deep link (`monitorcidadao://entenda/{esfera}`) e ainda não aplicada pela aba Entenda.
    /// A escolha da esfera vive na sessão, no ViewModel da aba; aqui só passa o pedido.
    public private(set) var esferaPedida: Esfera?

    public init(selectedTab: Tab = .inicio) {
        self.selectedTab = selectedTab
        routers = Dictionary(uniqueKeysWithValues: Tab.allCases.map { ($0, Router()) })
    }

    /// Router da aba (existe um para cada caso de `Tab`).
    public func router(for tab: Tab) -> Router {
        guard let router = routers[tab] else {
            preconditionFailure("sem Router para a aba \(tab)")   // invariável: o init cria um por caso
        }
        return router
    }

    /// Toque numa aba. Outra aba: seleciona (a pilha de cada aba fica como estava). A aba já selecionada:
    /// volta à raiz dela (`popToRoot`), como no Android (D-10).
    public func select(_ tab: Tab) {
        if tab == selectedTab {
            router(for: tab).popToRoot()
        } else {
            selectedTab = tab
        }
    }

    /// Aplica um deep link já interpretado.
    public func open(_ link: DeepLink) {
        selectedTab = link.tab
        let router = router(for: link.tab)
        router.dismissSheet()
        router.reset(link.stack)
        if let esfera = link.esfera { esferaPedida = esfera }
    }

    /// Entrega o pedido de esfera (uma vez) e o apaga.
    @discardableResult
    public func consumirEsferaPedida() -> Esfera? {
        defer { esferaPedida = nil }
        return esferaPedida
    }

    /// Interpreta e aplica `monitorcidadao://…`. Devolve `false` (e não muda nada) se a URL não é um link do app.
    @discardableResult
    public func open(url: URL) -> Bool {
        guard let link = DeepLink(url: url) else { return false }
        open(link)
        return true
    }
}
