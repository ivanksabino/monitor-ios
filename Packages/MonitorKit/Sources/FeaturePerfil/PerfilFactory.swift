import Domain
import Routing

/// O que o FeaturePerfil precisa que o App monte (o App implementa no `AppFactory`, com as dependências
/// concretas). Preview e teste usam uma factory falsa.
@MainActor
public protocol PerfilFactory {
    /// Perfil aberto na seção `secao` (`.posts` no push normal; `.dinheiro` pelo deep link `…/dinheiro`).
    func makePerfil(_ id: Pessoa.ID, secao: PerfilSecao, router: Router) -> PerfilView
    /// ViewModel filho da seção Dinheiro (criado pelo Perfil na primeira abertura do chip).
    func makeDinheiro(_ id: Pessoa.ID) -> DinheiroViewModel
    func makePost(_ id: Post.ID, router: Router) -> PostView
    /// Sheet "Alertas — em breve".
    func makeAlertas(_ id: Pessoa.ID, router: Router) -> AlertasView
    /// Sheet "Compartilhar perfil".
    func makeCompartilharPerfil(_ id: Pessoa.ID, router: Router) -> CompartilharPerfilView
}

extension PerfilFactory {
    /// Perfil na seção padrão (Posts).
    public func makePerfil(_ id: Pessoa.ID, router: Router) -> PerfilView {
        makePerfil(id, secao: .posts, router: router)
    }
}
