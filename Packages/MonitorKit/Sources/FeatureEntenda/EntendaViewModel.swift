import Analytics
import DesignSystem
import Domain
import Foundation
import Observation
import Routing

/// Aba Entenda (telas/04-entenda.md): fluxo em mão única (`state` + `send(action)`), mesmas ações no Android.
///
/// - Conteúdo: `EntendaRepository` (cache de 7 dias na tabela `conteudo` primeiro, revalida na rede ao abrir).
/// - Esfera: só na sessão (o ViewModel vive enquanto a aba existir; nada vai para o disco). Deep link
///   `monitorcidadao://entenda/{esfera}` chega pela `AppNavigation` (`esferaPedida`).
/// - UF do contexto estadual: `PreferenciaDeUF` (`explorar_uf`, a mesma do Explorar), relida a cada aparição.
/// - Navegação: `Router` da aba (leitura) e `AppNavigation` (link do card troca para a aba Explorar, sem empilhar).
@MainActor @Observable
public final class EntendaViewModel {
    public enum Status: Sendable, Equatable {
        /// Sem nada salvo e a rede ainda não respondeu: esqueleto "Carregando o Entenda".
        case carregando
        case conteudo
        /// Falha sem nada salvo: "Não foi possível carregar o Entenda." + "Tentar de novo".
        case erro(AppError)
    }

    public struct State: Equatable {
        /// Segmentado; Federal ao abrir, só na sessão.
        public var esfera: Esfera = .federal
        public var conteudo: Entenda?
        public var status: Status = .carregando
        /// O que está na tela veio do aparelho (a rede ainda não confirmou, ou falhou).
        public var doCache = false
        /// Cache na tela e a rede falhou: aviso "Mostrando dados salvos".
        public var mostrandoDadosSalvos = false
        /// UF do Explorar para o contexto estadual (`nil` = "Seu estado").
        public var uf: String?

        public init() {}
    }

    public enum Action: Sendable, Equatable {
        /// A aba apareceu: registra a tela, relê a UF e carrega se a carga anterior não terminou.
        case apareceu
        case puxouParaAtualizar
        /// "Tentar de novo" do erro sem cache.
        case tocouTentarDeNovo
        /// Segmentado Federal/Estadual/Municipal (idempotente).
        case tocouEsfera(Esfera)
        /// Deep link `monitorcidadao://entenda/{esfera}` (consome o pedido da `AppNavigation`).
        case recebeuEsferaDoLink(Esfera)
        /// Link do card ("Ver a bancada do seu estado"): troca para a aba Explorar.
        case tocouLinkDoPoder(Poder)
        /// Linha "Para saber mais": empilha a página de leitura.
        case tocouLeitura(String)
    }

    public private(set) var state = State()

    @ObservationIgnored private let repository: any EntendaRepository
    @ObservationIgnored private let preferencia: any PreferenciaDeUF
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let navigation: AppNavigation?
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing

    /// A carga do `apareceu` terminou (com sucesso ou erro). Cancelada no meio, continua `false`.
    @ObservationIgnored private var cargaConcluida = false
    /// Sobe a cada carga: só a resposta da mais recente vale.
    @ObservationIgnored private var geracao = 0

    /// - Parameter navigation: troca de aba do link do card e pedido de esfera do deep link (`nil` em previews).
    public init(
        repository: any EntendaRepository,
        preferencia: any PreferenciaDeUF,
        router: Router,
        navigation: AppNavigation?,
        analytics: Analytics,
        announcer: any A11yAnnouncing
    ) {
        self.repository = repository
        self.preferencia = preferencia
        self.router = router
        self.navigation = navigation
        self.analytics = analytics
        self.announcer = announcer
        state.uf = UnidadeFederativa.sigla(preferencia.ufSalva())
    }

    /// Esfera pedida por deep link e ainda não aplicada (a View reage com `.recebeuEsferaDoLink`).
    public var esferaPedida: Esfera? { navigation?.esferaPedida }

    /// Conteúdo da esfera selecionada.
    public var esferaAtual: ConteudoEsfera? { state.conteudo?.esfera(state.esfera) }

    /// Cards da esfera, na ordem do servidor, com os blocos de tipo desconhecido ignorados.
    public var cartoes: [CartaoDoPoder] { (esferaAtual?.poderes ?? []).map(CartaoDoPoder.init) }

    /// **Onde** da linha de contexto ("Brasil", "Paraíba", "Seu estado", "Sua cidade").
    public var onde: String { EntendaTextos.onde(state.esfera, conteudo: esferaAtual, uf: state.uf) }

    /// Linha de contexto inteira, como o leitor ouve ("Paraíba. Aqui é para entender…").
    public var contexto: String { EntendaTextos.contexto(onde: onde, nota: esferaAtual?.nota ?? "") }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            analytics.track(.telaVista(.entenda))
            state.uf = UnidadeFederativa.sigla(preferencia.ufSalva())
            guard !cargaConcluida else { return }
            await carregar(politica: .padrao)
            if !Task.isCancelled { cargaConcluida = true }

        case .puxouParaAtualizar:
            await carregar(politica: .ignorarCache)

        case .tocouTentarDeNovo:
            await carregar(politica: .padrao)

        case .tocouEsfera(let esfera):
            guard let nova = TabSelection.change(from: state.esfera, to: esfera) else { return }
            state.esfera = nova
            analytics.track(.entendaEsfera(esfera: nova.rawValue))

        case .recebeuEsferaDoLink(let esfera):
            navigation?.consumirEsferaPedida()
            state.esfera = esfera

        case .tocouLinkDoPoder:
            analytics.track(.entendaFoiExplorar)
            navigation?.select(.explorar)

        case .tocouLeitura(let id):
            analytics.track(.entendaLeitura(id: id))
            router.push(.leitura(id: id))
        }
    }

    // MARK: - Carga

    /// Cache válido primeiro (sem anúncio), depois a rede. Falha com conteúdo na tela só acende o aviso;
    /// sem nada na tela, vira o estado de erro (anunciado: o esqueleto focado sumiu).
    private func carregar(politica: PoliticaRede) async {
        geracao += 1
        let minhaGeracao = geracao

        if state.conteudo == nil {
            state.status = .carregando
            if let salvo = await repository.entendaSalvo(), minhaGeracao == geracao {
                state.conteudo = salvo
                state.doCache = true
                state.status = .conteudo
            }
        }
        guard minhaGeracao == geracao else { return }

        do {
            let novo = try await repository.buscarEntenda(politica: politica)
            guard minhaGeracao == geracao else { return }
            state.conteudo = novo
            state.doCache = false
            state.mostrandoDadosSalvos = false
            state.status = .conteudo
        } catch {
            guard minhaGeracao == geracao, let erro = AppError.from(error) else { return }
            if state.conteudo != nil {
                // Conteúdo salvo na tela: aviso discreto (um elemento), sem virar erro.
                state.mostrandoDadosSalvos = state.doCache
            } else {
                state.status = .erro(erro)
                announcer.announce(L10n.tr("entenda.erro"))
            }
        }
    }
}
