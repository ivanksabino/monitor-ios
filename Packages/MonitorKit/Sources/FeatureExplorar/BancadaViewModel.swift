import Analytics
import Domain
import Foundation
import Observation
import Routing

/// Tela "Bancada" (Ver todos): lista completa da bancada de uma UF numa casa, paginada pelo `Paginator`
/// (o `CursorPaginator` do Data, recebido pela factory), como os posts do Perfil.
@MainActor @Observable
public final class BancadaViewModel {
    public struct State: Equatable {
        public let uf: String
        public let casa: Casa
        public var itens: [PessoaComPresenca] = []
        /// Situação da lista (a View converte no esqueleto, no erro da primeira página e no rodapé).
        public var paginacao: StatusPagina = .ocioso
        /// Pull-to-refresh em andamento.
        public var atualizando = false
    }

    public enum Action: Sendable, Equatable {
        case apareceu
        /// Uma linha ficou visível: pede a próxima página se estiver perto do fim.
        case chegouPerto(Pessoa.ID)
        /// "Tentar de novo" (primeira página ou rodapé): repete exatamente a carga que falhou.
        case tocouTentarDeNovo
        case tocouPessoa(Pessoa.ID)
        case puxouParaAtualizar
    }

    public let uf: String
    public let casa: Casa

    @ObservationIgnored private let lista: any Paginator<PessoaComPresenca>
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private var telaVistaRegistrada = false

    public init(uf: String, casa: Casa, lista: any Paginator<PessoaComPresenca>, router: Router, analytics: Analytics) {
        self.uf = uf
        self.casa = casa
        self.lista = lista
        self.router = router
        self.analytics = analytics
    }

    /// Estado lido ao vivo da lista paginada.
    public var state: State {
        let pagina = lista.state
        var state = State(uf: uf, casa: casa)
        state.itens = pagina.itens
        state.paginacao = pagina.status
        state.atualizando = pagina.atualizando
        return state
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            if !telaVistaRegistrada {
                telaVistaRegistrada = true
                analytics.track(.telaVista(.bancada))
            }
            await lista.loadFirst()

        case .chegouPerto(let id):
            await lista.loadNextIfNeeded(atual: id)

        case .tocouTentarDeNovo:
            await lista.retry()

        case .tocouPessoa(let id):
            analytics.track(.explorarAbriuPerfil(origem: .listaCompleta))
            router.push(.perfil(id))

        case .puxouParaAtualizar:
            await lista.refresh()
        }
    }
}
