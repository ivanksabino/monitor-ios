import Domain
import Foundation
import Routing

/// O que o FeatureExplorar precisa que o App monte (o App implementa no `AppFactory`, com as dependências
/// concretas). Preview e teste usam uma factory falsa.
@MainActor
public protocol ExplorarFactory {
    /// Raiz da aba Explorar.
    func makeExplorar(router: Router) -> ExplorarView
    /// Tela "Bancada" (Ver todos), empilhada por `Route.bancada(uf:casa:)`.
    func makeBancada(uf: String, casa: Casa, router: Router) -> BancadaView
    /// Tela "Em breve", empilhada por `Route.emBreve(titulo:)`.
    func makeEmBreve(titulo: String, router: Router) -> EmBreveView
}
