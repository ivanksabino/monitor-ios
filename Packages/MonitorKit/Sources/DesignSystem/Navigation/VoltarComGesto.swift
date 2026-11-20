import SwiftUI
import UIKit

extension View {
    /// Mantém o gesto de voltar (deslizar da borda) numa tela que esconde a barra de navegação.
    ///
    /// Sem a barra, o UIKit deixa o `interactivePopGestureRecognizer` sem efeito. Este modificador troca o
    /// delegate do gesto **só da pilha onde a tela está**, enquanto ela está visível, e devolve o delegate
    /// original quando ela some. Nada é estendido em `UINavigationController`: as outras pilhas (sheets,
    /// `ShareLink`) não mudam. O gesto só começa com algo para voltar e sem transição em andamento
    /// (deslizar a borda durante um push/pop congela a pilha).
    public func voltarComGesto() -> some View {
        background {
            VoltarComGestoAncora()
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

/// Controller invisível que acha o `navigationController` da tela e instala o delegate do gesto.
private struct VoltarComGestoAncora: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private let delegado = DelegadoDoGestoDeVoltar()
        private weak var delegateOriginal: (any UIGestureRecognizerDelegate)?
        private weak var gesto: UIGestureRecognizer?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigationController, let gesto = navigationController.interactivePopGestureRecognizer else { return }
            delegado.navigationController = navigationController
            if gesto.delegate !== delegado {
                delegateOriginal = gesto.delegate
                gesto.delegate = delegado
            }
            self.gesto = gesto
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // Devolve o delegate do sistema para as telas com barra (que já voltam pelo gesto padrão).
            if let gesto, gesto.delegate === delegado {
                gesto.delegate = delegateOriginal
            }
        }
    }
}

/// Regra do gesto: só começa com mais de uma tela na pilha e sem transição em andamento.
final class DelegadoDoGestoDeVoltar: NSObject, UIGestureRecognizerDelegate {
    weak var navigationController: UINavigationController?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let navigationController else { return false }
        return Self.podeComecar(telas: navigationController.viewControllers.count, emTransicao: navigationController.transitionCoordinator != nil)
    }

    nonisolated static func podeComecar(telas: Int, emTransicao: Bool) -> Bool {
        telas > 1 && !emTransicao
    }
}
