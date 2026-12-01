import DesignSystem
import Domain
import FeatureAjustes
import FeatureEntenda
import FeatureExplorar
import FeatureFeed
import FeatureParticipe
import FeaturePerfil
import Routing
import SwiftUI

/// Implementa as factories de todas as features com as dependências concretas do `AppContainer`.
///
/// É o **único** lugar com o `switch` de `Route` → tela (e de `Sheet` → tela e `Routing.Tab` → raiz).
/// As telas voltam como enums (`TelaDaRota`, `TelaDaSheet`, `RaizDaAba`) para os testes conferirem o destino
/// sem renderizar nada.
@MainActor
final class AppFactory {
    let container: AppContainer

    init(container: AppContainer) {
        self.container = container
    }

    // MARK: - Switches

    /// Raiz de cada aba.
    func makeRaiz(_ tab: Routing.Tab, router: Router) -> RaizDaAba {
        switch tab {
        case .inicio: .inicio(makeFeed(router: router))
        case .explorar: .explorar(makeExplorar(router: router))
        case .entenda: .entenda(makeEntenda(router: router))
        case .participe: .participe(makeParticipe(router: router))
        case .voce: .voce(makeVoce(router: router))
        }
    }

    /// Tela empilhada por uma `Route` (push ou deep link).
    func make(_ route: Route, router: Router) -> TelaDaRota {
        switch route {
        case .perfil(let id, let secao): .perfil(makePerfil(id, secao: secao, router: router))
        case .post(let id): .post(makePost(id, router: router))
        case .bancada(let uf, let casa): .bancada(makeBancada(uf: uf, casa: casa, router: router))
        case .emBreve(let titulo): .emBreve(makeEmBreve(titulo: titulo, router: router))
        case .leitura(let id): .leitura(makeLeitura(id: id, router: router))
        case .tema, .veiculos: .emConstrucao(EmConstrucaoView(titulo: String(localized: "tela.em_breve"), testID: "em_breve_titulo"))
        }
    }

    /// Conteúdo de uma `Sheet` da aba.
    func make(_ sheet: Sheet, router: Router) -> TelaDaSheet {
        switch sheet {
        case .alertas(let id): .alertas(makeAlertas(id, router: router))
        case .compartilharPerfil(let id): .compartilharPerfil(makeCompartilharPerfil(id, router: router))
        case .compartilhar, .filtro: .emConstrucao(EmConstrucaoView(titulo: String(localized: "tela.em_breve"), testID: "em_breve_titulo"))
        }
    }
}

// MARK: - Factories das features

extension AppFactory: FeedFactory {
    func makeFeed(router: Router) -> FeedView {
        FeedView(viewModel: FeedViewModel(
            seguindo: container.seguindoRepository,
            importacao: container.importacaoDeSeguidos,
            router: router,
            analytics: container.analytics,
            announcer: container.announcer
        ))
    }
}

extension AppFactory: PerfilFactory {
    func makePerfil(_ id: Pessoa.ID, secao: PerfilSecao, router: Router) -> PerfilView {
        PerfilView(viewModel: PerfilViewModel(
            pessoaID: id,
            obterPerfil: container.obterPerfil,
            seguir: container.seguirPessoa,
            seguindoRepository: container.seguindoRepository,
            posts: container.makePaginatorPosts(id),
            router: router,
            analytics: container.analytics,
            featureFlags: container.featureFlags,
            announcer: container.announcer,
            secaoInicial: secao,
            modoDados: container.ajustes.modoDados,
            makeDinheiro: { self.makeDinheiro($0) }   // forte: a factory não guarda a tela (sem ciclo)
        ))
    }

    func makeDinheiro(_ id: Pessoa.ID) -> DinheiroViewModel {
        DinheiroViewModel(
            pessoaID: id,
            repository: container.dinheiroRepository,
            analytics: container.analytics,
            announcer: container.announcer
        )
    }

    func makePost(_ id: Post.ID, router: Router) -> PostView {
        PostView(viewModel: PostViewModel(postID: id, repository: container.postsRepository))
    }

    func makeAlertas(_ id: Pessoa.ID, router: Router) -> AlertasView {
        AlertasView(pessoaID: id) { router.dismissSheet() }
    }

    func makeCompartilharPerfil(_ id: Pessoa.ID, router: Router) -> CompartilharPerfilView {
        CompartilharPerfilView(pessoaID: id) { router.dismissSheet() }
    }
}

extension AppFactory: ExplorarFactory {
    func makeExplorar(router: Router) -> ExplorarView {
        ExplorarView(viewModel: ExplorarViewModel(
            bancadas: container.bancadaRepository,
            buscas: container.buscaRepository,
            preferencia: container.preferenciaDeUF,
            router: router,
            navigation: container.navigation,
            analytics: container.analytics,
            announcer: container.announcer
        ))
    }

    func makeBancada(uf: String, casa: Casa, router: Router) -> BancadaView {
        BancadaView(viewModel: BancadaViewModel(
            uf: uf,
            casa: casa,
            lista: container.makePaginatorBancada(uf: uf, casa: casa),
            router: router,
            analytics: container.analytics
        ))
    }

    func makeEmBreve(titulo: String, router: Router) -> EmBreveView {
        EmBreveView(titulo: titulo)
    }
}

extension AppFactory: EntendaFactory {
    func makeEntenda(router: Router) -> EntendaView {
        EntendaView(viewModel: EntendaViewModel(
            repository: container.entendaRepository,
            preferencia: container.preferenciaDeUF,
            router: router,
            navigation: container.navigation,
            analytics: container.analytics,
            announcer: container.announcer
        ))
    }

    func makeLeitura(id: String, router: Router) -> LeituraView {
        LeituraView(viewModel: LeituraViewModel(id: id, repository: container.entendaRepository, announcer: container.announcer))
    }
}

extension AppFactory: ParticipeFactory {
    func makeParticipe(router: Router) -> ParticipeView {
        ParticipeView(viewModel: ParticipeViewModel(analytics: container.analytics))
    }
}

extension AppFactory: VoceFactory {
    /// A leitura do "Sobre" entra pela `Route.leitura` no `make(_:router:)`, na pilha da aba Você.
    func makeVoce(router: Router) -> VoceView {
        VoceView(viewModel: VoceViewModel(
            seguindo: container.seguindoRepository,
            importacao: container.importacaoDeSeguidos,
            ajustes: container.ajustes,
            apagarDados: container.apagarDados,
            versao: container.versao,
            build: container.build,
            router: router,
            navigation: container.navigation,
            analytics: container.analytics,
            announcer: container.announcer
        ))
    }
}

// MARK: - Telas devolvidas pelos switches

enum RaizDaAba: View {
    case inicio(FeedView)
    case explorar(ExplorarView)
    case entenda(EntendaView)
    case participe(ParticipeView)
    case voce(VoceView)

    var body: some View {
        switch self {
        case .inicio(let view): view
        case .explorar(let view): view
        case .entenda(let view): view
        case .participe(let view): view
        case .voce(let view): view
        }
    }
}

enum TelaDaRota: View {
    case perfil(PerfilView)
    case post(PostView)
    case bancada(BancadaView)
    case emBreve(EmBreveView)
    case leitura(LeituraView)
    case emConstrucao(EmConstrucaoView)

    var body: some View {
        switch self {
        case .perfil(let view): view
        case .post(let view): view
        case .bancada(let view): view
        case .emBreve(let view): view
        case .leitura(let view): view
        case .emConstrucao(let view): view
        }
    }
}

enum TelaDaSheet: View {
    case alertas(AlertasView)
    case compartilharPerfil(CompartilharPerfilView)
    case emConstrucao(EmConstrucaoView)

    var body: some View {
        switch self {
        case .alertas(let view): view
        case .compartilharPerfil(let view): view
        case .emConstrucao(let view): view
        }
    }
}
