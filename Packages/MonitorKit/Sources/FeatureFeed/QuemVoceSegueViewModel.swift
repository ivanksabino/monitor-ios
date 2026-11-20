import Analytics
import DesignSystem
import Domain
import Observation
import Routing

/// Aba Início: "Quem você segue". Fluxo em mão única (`state` + `send(action)`), mesmas ações no Android.
///
/// A lista vem do aparelho (tabela `seguido`, LGPD): o `SeguindoRepository` observa o banco, então a tela
/// acompanha a importação inicial de `GET /v1/seguindo` e cada Seguir/Deixar de seguir feito no Perfil.
/// Enquanto a importação inicial não termina e a lista local está vazia, a tela fica no esqueleto (não diz
/// "você não segue ninguém" antes da hora); se ela falha com a lista vazia, mostra o erro com "Tentar de novo".
/// Sem regra de negócio, sem use case: a tela fala com as interfaces do Domain.
@MainActor @Observable
public final class QuemVoceSegueViewModel {
    public struct State: Equatable {
        public var pessoas: [PessoaResumo] = []
        /// Esqueleto "Carregando quem você segue".
        public var carregando = true
        /// Importação inicial falhou e não há ninguém salvo: mensagem + "Tentar de novo".
        public var erro: AppError?

        public init(pessoas: [PessoaResumo] = [], carregando: Bool = true, erro: AppError? = nil) {
            self.pessoas = pessoas
            self.carregando = carregando
            self.erro = erro
        }
    }

    public enum Action: Sendable, Equatable {
        /// A tela apareceu: observa a lista e a importação enquanto estiver visível (termina quando a `.task`
        /// da View cancela).
        case apareceu
        /// Toque numa linha: abre o Perfil na pilha da aba.
        case tocouPessoa(Pessoa.ID)
        /// "Tentar de novo" da tela de erro: refaz a importação inicial.
        case tocouTentarDeNovo
    }

    public private(set) var state = State()

    @ObservationIgnored private let seguindo: any SeguindoRepository
    @ObservationIgnored private let importacao: any ImportacaoDeSeguidos
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing

    /// Última leitura do banco (`nil` = ainda não chegou).
    @ObservationIgnored private var lidas: [PessoaResumo]?
    @ObservationIgnored private var status: StatusImportacao = .importando

    public init(
        seguindo: any SeguindoRepository,
        importacao: any ImportacaoDeSeguidos,
        router: Router,
        analytics: Analytics,
        announcer: any A11yAnnouncing
    ) {
        self.seguindo = seguindo
        self.importacao = importacao
        self.router = router
        self.analytics = analytics
        self.announcer = announcer
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            analytics.track(.telaVista(.inicio))
            async let lista: Void = observarLista()
            async let importacao: Void = observarImportacao()
            _ = await (lista, importacao)

        case .tocouPessoa(let id):
            router.push(.perfil(id))

        case .tocouTentarDeNovo:
            await importacao.importar()
        }
    }

    private func observarLista() async {
        for await pessoas in seguindo.observarSeguidos() {
            lidas = pessoas
            atualizar()
        }
    }

    private func observarImportacao() async {
        for await novo in importacao.observarStatus() {
            status = novo
            atualizar()
        }
    }

    private func atualizar() {
        let pessoas = lidas ?? []
        let erroAntes = state.erro
        var novo = State(pessoas: pessoas, carregando: false, erro: nil)
        if lidas == nil {
            novo.carregando = true
        } else if pessoas.isEmpty {
            switch status {
            case .importando: novo.carregando = true
            case .falhou(let erro): novo.erro = erro
            case .concluida: break
            }
        }
        state = novo
        // Esqueleto → erro: o elemento focado sumiu; o leitor de tela ouve o motivo (a11y-nativo §10).
        if erroAntes == nil, let erro = novo.erro {
            announcer.announce(Self.mensagem(erro))
        }
    }

    /// Mensagem da tela de erro do Início.
    static func mensagem(_ erro: AppError) -> String {
        switch erro {
        case .semConexao: L10n.tr("inicio.erro.sem_conexao")
        default: L10n.tr("inicio.erro.generico")
        }
    }
}
