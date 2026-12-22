import Analytics
import DesignSystem
import Domain
import Foundation
import Observation

/// Seção Dinheiro do Perfil (`telas/02-dinheiro.md`): ViewModel **filho** do `PerfilViewModel`, criado por
/// `PerfilFactory.makeDinheiro(id)` na primeira seleção do chip (ou pelo deep link) e mantido enquanto o
/// Perfil estiver na pilha. Mesmo fluxo em mão única do Perfil (`state` + `send(action)`), mesmas ações no Android.
///
/// Carga: cache primeiro (`dinheiroSalvo`), revalida na rede (`revalidarDinheiro`). Erro de revalidação com
/// cache **nunca** vira estado de erro: liga o aviso "Mostrando dados salvos de …".
@MainActor @Observable
public final class DinheiroViewModel {
    /// Situação da seção (mesmos nomes do Android).
    public enum StatusDinheiro: Sendable, Equatable {
        /// Primeira carga sem nada salvo: esqueleto "Carregando dinheiro".
        case carregando
        case conteudo
        /// Nenhum bloco com dado: cota, emendas e patrimônio ausentes (D-41) ou vazios.
        case vazio
        /// Falha sem nada salvo: mensagem + "Tentar de novo".
        case erro(AppError)
    }

    public struct State: Equatable {
        public var status: StatusDinheiro = .carregando
        public var dinheiro: DinheiroDaPessoa?
        /// O conteúdo na tela veio do aparelho (a rede ainda não respondeu ou falhou).
        public var doCache = false
        /// Falha da revalidação com conteúdo na tela (não vira estado de erro).
        public var erroRevalidacao: AppError?
        /// Mês do gráfico da cota; padrão = o último da lista.
        public var mesSelecionado: AnoMes?
        /// "Mostrando dados salvos de <data>": conteúdo do cache e a revalidação falhou. A View não mostra este
        /// aviso quando o do Perfil já está visível (um aviso por tela).
        public var mostraAvisoCache = false
    }

    public enum Action: Sendable, Equatable {
        /// A seção apareceu. Carrega só na primeira vez (ou se a carga anterior foi cancelada no meio).
        case apareceu
        /// Toque num mês do gráfico (idempotente).
        case tocouMes(AnoMes)
        /// "Tentar de novo" do erro sem cache.
        case tocouTentarDeNovo
        /// Pull-to-refresh com a seção Dinheiro selecionada (o Perfil repassa).
        case puxouParaAtualizar
        /// "Ver as N notas na Câmara/no Senado".
        case tocouVerNotas
    }

    /// Efeito de uma ação que a View executa (canal de efeitos; Android: `Channel`/`SharedFlow`).
    public enum Efeito: Sendable, Equatable {
        /// Abrir no navegador do sistema (`openURL`).
        case abrirNoNavegador(URL)
    }

    public let pessoaID: Pessoa.ID
    public private(set) var state = State()
    /// Canal de efeitos: fila que a View executa e esvazia com `consumirEfeitos()` (observável, então sobrevive
    /// à View sair e voltar, ao contrário de um `AsyncStream` que termina quando o consumidor é cancelado).
    public private(set) var efeitos: [Efeito] = []

    @ObservationIgnored private let repository: any DinheiroRepository
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing
    /// A carga do `apareceu` terminou (com sucesso ou erro). Cancelada no meio, continua `false`.
    @ObservationIgnored private var cargaConcluida = false
    /// Sobe a cada carga: só a resposta da carga mais recente muda a tela.
    @ObservationIgnored private var geracaoCarga = 0

    public init(
        pessoaID: Pessoa.ID,
        repository: any DinheiroRepository,
        analytics: Analytics,
        announcer: any A11yAnnouncing
    ) {
        self.pessoaID = pessoaID
        self.repository = repository
        self.analytics = analytics
        self.announcer = announcer
    }

    /// Entrega e esvazia os efeitos pendentes (a View chama ao ver a fila mudar).
    public func consumirEfeitos() -> [Efeito] {
        defer { efeitos = [] }
        return efeitos
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            guard !cargaConcluida else { return }
            await carregar(politica: .padrao)
            if !Task.isCancelled { cargaConcluida = true }

        case .tocouMes(let mes):
            selecionar(mes)

        case .tocouTentarDeNovo:
            await carregar(politica: .padrao)

        case .puxouParaAtualizar:
            await carregar(politica: .ignorarCache)

        case .tocouVerNotas:
            guard let url = state.dinheiro?.cota?.notasURL else { return }
            analytics.track(.abriuLinkExterno(pessoaID: pessoaID.rawValue, destino: Self.destinoNotasCota))
            efeitos.append(.abrirNoNavegador(url))
        }
    }

    /// Valor do parâmetro `destino` do `abriu_link_externo` para a lista de notas da cota.
    static let destinoNotasCota = "notas_cota"

    // MARK: - Carga

    private func carregar(politica: PoliticaRede) async {
        geracaoCarga += 1
        let minhaGeracao = geracaoCarga

        if state.dinheiro == nil, let salvo = await repository.dinheiroSalvo(pessoaID), minhaGeracao == geracaoCarga {
            aplicar(salvo, doCache: true)
        }
        do {
            let novo = try await repository.revalidarDinheiro(pessoaID, politica: politica)
            guard minhaGeracao == geracaoCarga else { return }
            aplicar(novo, doCache: false)
        } catch {
            guard minhaGeracao == geracaoCarga, let erro = AppError.from(error) else { return }
            analytics.track(.erroDeRede(tela: .perfil, codigo: Self.codigo(erro)))
            if state.dinheiro != nil {
                // Com conteúdo na tela, a falha só acende o aviso (nunca vira estado de erro, sem anúncio).
                state.erroRevalidacao = erro
                state.mostraAvisoCache = state.doCache
            } else {
                // Carregando → erro, ou erro → erro de novo ("Tentar de novo" que falhou): o leitor ouve o motivo
                // (o foco está no chip ou continua no botão; a11y-nativo §10).
                state.status = .erro(erro)
                announcer.announce(DinheiroTextos.mensagemErro)
            }
        }
    }

    private func aplicar(_ dinheiro: DinheiroDaPessoa, doCache: Bool) {
        state.dinheiro = dinheiro
        state.doCache = doCache
        if !doCache {
            state.erroRevalidacao = nil
        }
        state.mostraAvisoCache = doCache && state.erroRevalidacao != nil
        state.status = dinheiro.vazio ? .vazio : .conteudo
        // Mantém o mês escolhido se ele ainda existe; senão, o último.
        let meses = dinheiro.cota?.meses.map(\.mes) ?? []
        if let atual = state.mesSelecionado, meses.contains(atual) { return }
        state.mesSelecionado = meses.last
    }

    // MARK: - Mês

    /// Troca idempotente (contrato de abas): tocar no mês já selecionado não faz nada. O foco fica na barra,
    /// que já fala mês + valor + selecionado; o anúncio leva só o resto do detalhe.
    private func selecionar(_ mes: AnoMes) {
        guard let escolhido = state.dinheiro?.cota?.mes(mes) else { return }
        if let atual = state.mesSelecionado, TabSelection.change(from: atual, to: mes) == nil { return }
        let novo = mes
        state.mesSelecionado = novo
        analytics.track(.selecionouMesCota(pessoaID: pessoaID.rawValue, mes: novo.texto))
        if let resto = DinheiroTextos.restoDoDetalhe(escolhido) {
            announcer.announce(resto)
        }
    }

    // MARK: - Apoio

    /// Código do `erro_de_rede` (sem dado pessoal).
    static func codigo(_ erro: AppError) -> String {
        switch erro {
        case .semConexao: "sem_conexao"
        case .naoEncontrado: "nao_encontrado"
        case .muitasRequisicoes: "muitas_requisicoes"
        case .servidorIndisponivel: "servidor_indisponivel"
        case .naoAutorizado: "nao_autorizado"
        case .dadosInvalidos: "dados_invalidos"
        case .desconhecido: "desconhecido"
        }
    }
}
