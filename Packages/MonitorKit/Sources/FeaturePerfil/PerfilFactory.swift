import Domain
import Routing

/// O que o FeaturePerfil precisa que o App monte (o App implementa no `AppFactory`, com as dependências
/// concretas). Preview e teste usam uma factory falsa.
@MainActor
public protocol PerfilFactory {
    func makePerfil(_ id: Pessoa.ID, router: Router) -> PerfilView
    func makePost(_ id: Post.ID, router: Router) -> PostView
    /// Sheet "Alertas — em breve".
    func makeAlertas(_ id: Pessoa.ID, router: Router) -> AlertasView
    /// Sheet "Compartilhar perfil".
    func makeCompartilharPerfil(_ id: Pessoa.ID, router: Router) -> CompartilharPerfilView
}
