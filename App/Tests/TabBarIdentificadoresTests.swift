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
        window.rootViewController = UIHostingController(rootView: RootView(factory: factory, navigation: container.navigation))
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
    }

    @Test("Aplicar numa UITabBar avulsa grava os ids nos itens")
    func aplicarNosItens() {
        let tabBar = UITabBar()
        tabBar.items = Routing.Tab.allCases.map { UITabBarItem(title: $0.titulo, image: nil, tag: 0) }
        IdentificadoresDaTabBar.Controlador.aplicar(em: tabBar)
        #expect((tabBar.items ?? []).map(\.accessibilityIdentifier) == Routing.Tab.allCases.map(\.testID))
    }
}
