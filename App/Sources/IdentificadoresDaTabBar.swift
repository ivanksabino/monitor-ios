import Routing
import SwiftUI
import UIKit

/// Põe `tab_<nome>` (a11y-nativo §17) nos botões da barra de abas.
///
/// No iOS 18 a `TabView` é uma `UITabBarController` por baixo, e `.accessibilityIdentifier` no `Tab` não
/// chega ao botão da `UITabBar`. Este controlador invisível, dentro do conteúdo de uma aba, sobe até a
/// `UITabBarController` e grava o identificador em cada `UITabBarItem` (o botão o herda do item) e, por
/// garantia, no próprio botão.
///
/// BUG-013: o SwiftUI pode recriar itens e botões da barra fora de qualquer aparição desta view (no QA, depois que
/// a lista do Perfil paginava); o botão novo cai no id da imagem (o nome do SF Symbol). Por isso, além da aparição,
/// a própria `UITabBar` reaplica os ids **a cada passada de layout** (`ReaplicacaoNoLayout`): toda recriação de
/// item ou botão passa por um `layoutSubviews` da barra. Sem timer e sem polling.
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
            #if DEBUG
            // Só em Debug: o id de teste serve à automação (o leitor de tela fala o nome da aba), e trocar a classe
            // de uma view do SwiftUI em tempo de execução não é risco que valha correr no build de loja.
            ReaplicacaoNoLayout.instalar(em: tabBar)
            #endif
            Self.aplicar(em: tabBar)
        }

        /// Item `i` da barra = `Routing.Tab.allCases[i]` (a `TabView` cria os itens na ordem do `ForEach`).
        /// - Parameter layout: força o layout antes de achar os botões (`false` quando já está dentro do layout).
        static func aplicar(em tabBar: UITabBar, layout: Bool = true) {
            let ids = Routing.Tab.allCases.map(\.testID)
            for (item, id) in zip(tabBar.items ?? [], ids) where item.accessibilityIdentifier != id {
                item.accessibilityIdentifier = id
            }
            if layout { tabBar.layoutIfNeeded() }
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

/// Faz uma `UITabBar` reaplicar os `tab_<nome>` ao fim de cada `layoutSubviews` (BUG-013).
///
/// A barra é da `UITabBarController` do SwiftUI (não dá para trocar por uma subclasse nossa na criação), então a
/// instância passa a uma subclasse criada em tempo de execução, a mesma técnica do KVO: a subclasse só acrescenta o
/// `layoutSubviews` (chama o original e reaplica os ids) e responde `class` com a classe original, para o UIKit e o
/// SwiftUI continuarem vendo o mesmo tipo. Idempotente; uma subclasse por classe original.
@MainActor
enum ReaplicacaoNoLayout {
    static let prefixo = "MonitorIdsDaTabBar_"

    /// A barra já reaplica os ids no layout.
    static func instalado(em tabBar: UITabBar) -> Bool {
        object_getClass(tabBar).map { NSStringFromClass($0).hasPrefix(prefixo) } ?? false
    }

    static func instalar(em tabBar: UITabBar) {
        guard !instalado(em: tabBar), let original = object_getClass(tabBar) else { return }
        let nomeOriginal = NSStringFromClass(original)
        // Instância já trocada pelo KVO: subclassear por cima quebraria o KVO; fica só a reaplicação na aparição.
        guard !nomeOriginal.hasPrefix("NSKVONotifying_"), let subclasse = subclasse(de: original, nome: prefixo + nomeOriginal) else {
            return
        }
        object_setClass(tabBar, subclasse)
    }

    private static func subclasse(de original: AnyClass, nome: String) -> AnyClass? {
        if let existente = NSClassFromString(nome) { return existente }
        guard let nova = objc_allocateClassPair(original, nome, 0) else { return nil }

        let layout = #selector(UIView.layoutSubviews)
        typealias Layout = @convention(c) (AnyObject, Selector) -> Void
        let layoutOriginal = unsafeBitCast(class_getMethodImplementation(original, layout), to: Layout.self)
        let novoLayout: @convention(block) (AnyObject) -> Void = { objeto in
            layoutOriginal(objeto, layout)
            guard let tabBar = objeto as? UITabBar else { return }
            MainActor.assumeIsolated {
                IdentificadoresDaTabBar.Controlador.aplicar(em: tabBar, layout: false)
            }
        }
        class_addMethod(nova, layout, imp_implementationWithBlock(novoLayout), "v@:")

        let classe = NSSelectorFromString("class")
        let novaClasse: @convention(block) (AnyObject) -> AnyClass = { _ in original }
        class_addMethod(nova, classe, imp_implementationWithBlock(novaClasse), "#@:")

        objc_registerClassPair(nova)
        return nova
    }
}
