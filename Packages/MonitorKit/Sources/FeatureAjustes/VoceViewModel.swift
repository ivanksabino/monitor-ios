import Analytics
import DesignSystem
import Domain
import Foundation
import Observation
import Routing

/// Aba Você (telas/05-voce.md): escolhas **deste aparelho**, sem conta no MVP (D-36). Fluxo em mão única
/// (`state` + `send(action)`), mesmas ações no Android.
///
/// - "N pessoas que você segue": lista do aparelho (`SeguindoRepository`, a mesma do Início) e o andamento da
///   importação inicial. Sem dado (lendo, ou lista vazia antes da importação terminar) a linha some.
/// - Notificações, modo dados e tema: `AjustesDoAparelho` (Preferences). O tema vale para o app todo na hora.
/// - "Apagar dados deste aparelho": `ApagarDadosDoAparelho`, depois de confirmar no diálogo do sistema.
/// - Navegação: "Sobre" empilha a leitura na pilha da aba; "pessoas que você segue" troca para a aba Início.
@MainActor @Observable
public final class VoceViewModel {
    public struct State: Equatable {
        /// Quantas pessoas você segue (`nil` = sem dado: a linha não aparece).
        public var seguindo: Int?
        public var notificacoes: [TipoNotificacao: Bool]
        public var modoDados: Bool
        public var tema: TemaDoApp
        /// Sheet "Tema" aberta.
        public var escolhendoTema = false
        /// Diálogo "Apagar dados deste aparelho?" aberto.
        public var confirmandoApagar = false

        public init(
            seguindo: Int? = nil,
            notificacoes: [TipoNotificacao: Bool] = Dictionary(uniqueKeysWithValues: TipoNotificacao.allCases.map { ($0, $0.padrao) }),
            modoDados: Bool = false,
            tema: TemaDoApp = .auto
        ) {
            self.seguindo = seguindo
            self.notificacoes = notificacoes
            self.modoDados = modoDados
            self.tema = tema
        }

        public func notificacao(_ tipo: TipoNotificacao) -> Bool { notificacoes[tipo] ?? tipo.padrao }
    }

    public enum Action: Sendable, Equatable {
        /// A aba apareceu: registra a tela, relê as escolhas e acompanha a contagem de seguidos enquanto estiver
        /// visível (termina quando a `.task` da View cancela).
        case apareceu
        /// "3 pessoas que você segue": seleciona a aba Início (sem empilhar).
        case tocouSeguindo
        case alternouNotificacao(TipoNotificacao, ligada: Bool)
        case alternouModoDados(Bool)
        /// Botão "Tema": abre a sheet.
        case tocouTema
        case escolheuTema(TemaDoApp)
        /// Sheet fechada sem escolher (Fechar ou gesto).
        case fechouSeletorTema
        /// Botão "Apagar dados deste aparelho": abre o diálogo de confirmação.
        case tocouApagar
        case confirmouApagar
        case cancelouApagar
        /// "Sobre": empilha a página de leitura (`fontes-e-metodologia`, `como-usamos-ia`).
        case tocouLeitura(String)
    }

    /// Ids das leituras do "Sobre", na ordem da tela.
    public nonisolated static let leiturasSobre = ["fontes-e-metodologia", "como-usamos-ia"]

    public private(set) var state: State
    /// Versão e build reais do app ("1.0" e "42").
    public let versao: String
    public let build: String

    @ObservationIgnored private let seguindoRepository: any SeguindoRepository
    @ObservationIgnored private let importacao: any ImportacaoDeSeguidos
    @ObservationIgnored private let ajustes: any AjustesDoAparelho
    @ObservationIgnored private let apagarDados: any ApagarDadosDoAparelho
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let navigation: AppNavigation?
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing

    /// Última leitura do banco (`nil` = ainda não chegou) e status da importação inicial.
    @ObservationIgnored private var lidas: Int?
    @ObservationIgnored private var status: StatusImportacao = .importando

    /// - Parameter navigation: troca para a aba Início (`nil` em previews).
    public init(
        seguindo: any SeguindoRepository,
        importacao: any ImportacaoDeSeguidos,
        ajustes: any AjustesDoAparelho,
        apagarDados: any ApagarDadosDoAparelho,
        versao: String,
        build: String,
        router: Router,
        navigation: AppNavigation?,
        analytics: Analytics,
        announcer: any A11yAnnouncing
    ) {
        seguindoRepository = seguindo
        self.importacao = importacao
        self.ajustes = ajustes
        self.apagarDados = apagarDados
        self.versao = versao
        self.build = build
        self.router = router
        self.navigation = navigation
        self.analytics = analytics
        self.announcer = announcer
        state = State()
        lerAjustes()
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            analytics.track(.telaVista(.voce))
            lerAjustes()
            async let lista: Void = observarLista()
            async let importacao: Void = observarImportacao()
            _ = await (lista, importacao)

        case .tocouSeguindo:
            analytics.track(.voceFoiInicio)
            navigation?.select(.inicio)

        case .alternouNotificacao(let tipo, let ligada):
            guard state.notificacao(tipo) != ligada else { return }
            ajustes.definirNotificacao(tipo, ligada: ligada)
            state.notificacoes[tipo] = ligada
            analytics.track(.voceNotificacao(tipo: tipo.rawValue, ligado: ligada))

        case .alternouModoDados(let ligado):
            guard state.modoDados != ligado else { return }
            ajustes.modoDados = ligado
            state.modoDados = ligado
            analytics.track(.voceModoDados(ligado: ligado))

        case .tocouTema:
            state.escolhendoTema = true

        case .escolheuTema(let tema):
            state.escolhendoTema = false
            guard tema != state.tema else { return }
            ajustes.tema = tema
            state.tema = tema
            analytics.track(.voceTema(tema: tema.rawValue))

        case .fechouSeletorTema:
            state.escolhendoTema = false

        case .tocouApagar:
            state.confirmandoApagar = true

        case .cancelouApagar:
            state.confirmandoApagar = false

        case .confirmouApagar:
            state.confirmandoApagar = false
            await apagarDados.apagar()
            lerAjustes()
            analytics.track(.voceApagouDados)
            announcer.announce(L10n.tr("voce.apagar.anuncio"))

        case .tocouLeitura(let id):
            analytics.track(.voceLeitura(id: id))
            router.push(.leitura(id: id))
        }
    }

    // MARK: - Apoio

    /// Escolhas salvas no aparelho (outra tela ou o "Apagar" podem ter mudado).
    private func lerAjustes() {
        state.notificacoes = Dictionary(uniqueKeysWithValues: TipoNotificacao.allCases.map { ($0, ajustes.notificacao($0)) })
        state.modoDados = ajustes.modoDados
        state.tema = ajustes.tema
    }

    private func observarLista() async {
        for await pessoas in seguindoRepository.observarSeguidos() {
            lidas = pessoas.count
            atualizarSeguindo()
        }
    }

    private func observarImportacao() async {
        for await novo in importacao.observarStatus() {
            status = novo
            atualizarSeguindo()
        }
    }

    /// Mesma regra do Início: lista vazia antes de a importação terminar não é "0" (é "ainda não sei").
    private func atualizarSeguindo() {
        guard let lidas else {
            state.seguindo = nil
            return
        }
        if lidas == 0, status != .concluida {
            state.seguindo = nil
        } else {
            state.seguindo = lidas
        }
    }
}
