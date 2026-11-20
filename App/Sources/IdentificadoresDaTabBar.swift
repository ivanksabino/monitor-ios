import Routing
import SwiftUI
import UIKit

/// Põe `tab_<nome>` (a11y-nativo §17) nos botões da barra de abas.
///
/// No iOS 18 a `TabView` é uma `UITabBarController` por baixo, e `.accessibilityIdentifier` no `Tab` não
/// chega ao botão da `UITabBar`. Este controlador invisível, dentro do conteúdo de uma aba, sobe até a
/// `UITabBarController` e grava o identificador em cada `UITabBarItem` (o botão o herda do item) e, por
/// garantia, no próprio botão. Reaplica a cada aparição e atualização, porque o SwiftUI pode recriar os itens.
struct IdentificadoresDaTabBar: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controlador { Controlador() }

    func updateUIViewController(_ controller: Controlador, context: Context) {
        controller.aplicar()
    }

    final class Controlador: UIViewController {
        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            view.accessibilityElementsHidden = true
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            aplicar()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            aplicar()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            aplicar()
        }

        func aplicar() {
            guard let tabBar = tabBarController?.tabBar else { return }
            Self.aplicar(em: tabBar)
        }

        /// Item `i` da barra = `Routing.Tab.allCases[i]` (a `TabView` cria os itens na ordem do `ForEach`).
        static func aplicar(em tabBar: UITabBar) {
            let ids = Routing.Tab.allCases.map(\.testID)
            for (item, id) in zip(tabBar.items ?? [], ids) where item.accessibilityIdentifier != id {
                item.accessibilityIdentifier = id
            }
            tabBar.layoutIfNeeded()
            let botoes = tabBar.subviews
                .filter { $0 is UIControl }
                .sorted { $0.frame.minX < $1.frame.minX }
            guard botoes.count == ids.count else { return }
            let ordenados = tabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft ? Array(botoes.reversed()) : botoes
            for (botao, id) in zip(ordenados, ids) where botao.accessibilityIdentifier != id {
                botao.accessibilityIdentifier = id
            }
        }
    }
}
