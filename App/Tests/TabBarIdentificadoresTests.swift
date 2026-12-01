import Foundation
@testable import MonitorCidadao
import Routing
import SwiftUI
import Testing
import UIKit

/// BUG-003 (QA r1): `tab_<nome>` precisa chegar ao botão da `UITabBar`, que é o elemento que o VoiceOver,
/// o XCUITest e o idb/Trail enxergam. Monta a `RootView` real numa janela do app hospedeiro e confere os botões.
@MainActor
@Suite("Barra de abas: identificadores de teste", .serialized)
struct TabBarIdentificadoresTests {
    private func tabBar(em view: UIView) -> UITabBar? {
        if let tabBar = view as? UITabBar { return tabBar }
        for sub in view.subviews {
            if let achado = tabBar(em: sub) { return achado }
        }
        return nil
    }

    private func botoes(_ tabBar: UITabBar) -> [UIView] {
        tabBar.subviews.filter { $0 is UIControl }.sorted { $0.frame.minX < $1.frame.minX }
    }

    @Test("Cada botão da UITabBar (e o UITabBarItem) tem tab_inicio … tab_voce, na ordem das abas")
    func identificadoresNosBotoes() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        let factory = AppFactory(container: container)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(factory: factory, navigation: container.navigation, ajustes: container.ajustes))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let esperado = Routing.Tab.allCases.map(\.testID)
        var barra: UITabBar?
        for _ in 0..<100 {
            window.layoutIfNeeded()
            barra = tabBar(em: window)
            if let barra, botoes(barra).map(\.accessibilityIdentifier) == esperado { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let tabBar = try #require(barra)
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) == esperado)
        #expect(botoes(tabBar).map(\.accessibilityIdentifier) == esperado)
        // BUG-013: a barra do app reaplica os ids em cada layout (sobrevive à recriação dos itens pelo SwiftUI).
        #expect(ReaplicacaoNoLayout.instalado(em: tabBar))
        #expect(tabBar.isKind(of: UITabBar.self))
    }

    /// Itens como o SwiftUI cria: a imagem do SF Symbol traz o nome do símbolo como id (é nele que o botão cai).
    private static func itensRecriados() -> [UITabBarItem] {
        Routing.Tab.allCases.map { tab in
            let imagem = UIImage(systemName: tab.icone)
            imagem?.accessibilityIdentifier = tab.icone
            return UITabBarItem(title: tab.titulo, image: imagem, tag: 0)
        }
    }

    @Test("BUG-013: itens e botões recriados voltam a ter tab_<nome> no layout seguinte, sem nova aparição")
    func idsSobrevivemARecriacao() {
        let tabBar = UITabBar(frame: CGRect(x: 0, y: 0, width: 393, height: 83))
        tabBar.items = Self.itensRecriados()
        ReaplicacaoNoLayout.instalar(em: tabBar)
        ReaplicacaoNoLayout.instalar(em: tabBar)   // idempotente
        #expect(ReaplicacaoNoLayout.instalado(em: tabBar))
        #expect(type(of: tabBar) == UITabBar.self, "a classe vista de fora continua a original")
        tabBar.layoutIfNeeded()
        let esperado = Routing.Tab.allCases.map(\.testID)
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) == esperado)
        #expect(botoes(tabBar).map(\.accessibilityIdentifier) == esperado)

        // O SwiftUI troca os itens (objetos novos, id só na imagem): nenhuma view aparece de novo.
        tabBar.items = Self.itensRecriados()
        tabBar.layoutIfNeeded()
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) == esperado)
        #expect(botoes(tabBar).map(\.accessibilityIdentifier) == esperado)
        #expect(!botoes(tabBar).contains { Routing.Tab.allCases.map(\.icone).contains($0.accessibilityIdentifier ?? "") })
    }

    @Test("Sem o gancho, a recriação perde os ids (o cenário do BUG-013)")
    func semGanchoPerde() {
        let tabBar = UITabBar(frame: CGRect(x: 0, y: 0, width: 393, height: 83))
        tabBar.items = Self.itensRecriados()
        IdentificadoresDaTabBar.Controlador.aplicar(em: tabBar)
        tabBar.items = Self.itensRecriados()
        tabBar.layoutIfNeeded()
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) != Routing.Tab.allCases.map(\.testID))
    }

    @Test("Aplicar numa UITabBar avulsa grava os ids nos itens")
    func aplicarNosItens() {
        let tabBar = UITabBar()
        tabBar.items = Routing.Tab.allCases.map { UITabBarItem(title: $0.titulo, image: nil, tag: 0) }
        IdentificadoresDaTabBar.Controlador.aplicar(em: tabBar)
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) == Routing.Tab.allCases.map(\.testID))
    }
}
