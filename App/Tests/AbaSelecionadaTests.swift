import Domain
import Foundation
@testable import MonitorCidadao
import Routing
import SwiftUI
import Testing
import UIKit

/// D-10: tocar na aba já selecionada volta à raiz dela. Monta a `RootView` real numa janela do app hospedeiro
/// e toca no botão da `UITabBar`, para provar que o toque chega ao `AppNavigation.select` pelo `TabView`.
@MainActor
@Suite("Barra de abas: tocar na aba selecionada", .serialized)
struct AbaSelecionadaTests {
    private func tabBar(em view: UIView) -> UITabBar? {
        if let tabBar = view as? UITabBar { return tabBar }
        for sub in view.subviews {
            if let achado = tabBar(em: sub) { return achado }
        }
        return nil
    }

    private func botoes(_ tabBar: UITabBar) -> [UIControl] {
        tabBar.subviews.compactMap { $0 as? UIControl }.sorted { $0.frame.minX < $1.frame.minX }
    }

    private func rodar(_ window: UIWindow, vezes: Int = 10) async throws {
        for _ in 0..<vezes {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    @Test("Toque na aba selecionada esvazia a pilha dela; atualizações da tela sozinhas não esvaziam")
    func tocarNaSelecionada() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        let factory = AppFactory(container: container)
        let navigation = container.navigation
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(factory: factory, navigation: navigation, ajustes: container.ajustes))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var barra: UITabBar?
        for _ in 0..<100 {
            window.layoutIfNeeded()
            barra = tabBar(em: window)
            if let barra, botoes(barra).count == Routing.Tab.allCases.count { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        let tabBar = try #require(barra)
        let botoes = botoes(tabBar)
        try #require(botoes.count == Routing.Tab.allCases.count)

        // A pilha da aba não é esvaziada só por a tela se atualizar (o setter do TabView não roda sozinho).
        navigation.router(for: .inicio).push(.perfil("cam-1001"))
        try await rodar(window)
        #expect(navigation.router(for: .inicio).path == [.perfil("cam-1001")])

        // Toque na aba Início, que já está selecionada: volta à raiz.
        botoes[0].sendActions(for: .touchUpInside)
        try await rodar(window)
        #expect(navigation.selectedTab == .inicio)
        #expect(navigation.router(for: .inicio).path.isEmpty)

        // Toque em outra aba só troca a aba (e a pilha dela fica como estava).
        navigation.router(for: .explorar).push(.tema("t-1"))
        botoes[1].sendActions(for: .touchUpInside)
        try await rodar(window)
        #expect(navigation.selectedTab == .explorar)
        #expect(navigation.router(for: .explorar).path == [.tema("t-1")])
    }
}
