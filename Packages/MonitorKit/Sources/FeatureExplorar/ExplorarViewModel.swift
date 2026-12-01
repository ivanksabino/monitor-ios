import Analytics
import DesignSystem
import Domain
import Foundation
import Observation
import Routing

/// Aba Explorar (telas/03-explorar.md): fluxo em mão única (`state` + `send(action)`), mesmas ações no Android.
///
/// - Bancada: `BancadaRepository` (cache na tabela `bancada` primeiro, revalida a primeira página na rede).
/// - UF: `PreferenciaDeUF` (`explorar_uf` no aparelho; PB na primeira abertura).
/// - Busca: `BuscaRepository`, com debounce de 300 ms e mínimo de 2 caracteres; anúncio único por resposta.
/// - Navegação: `Router` da aba (Perfil, Bancada, Em breve) e `AppNavigation` (card do Entenda troca de aba).
///
/// `send` é `async` e termina quando o efeito da ação termina (a busca é a exceção: `digitou` só agenda,
/// e o resultado chega depois do debounce).
@MainActor @Observable
public final class ExplorarViewModel {
    /// Situação do card "Sua bancada em Brasília".
    public enum StatusBancada: Sendable, Equatable {
        /// Sem nada salvo e a rede ainda não respondeu: esqueleto "Carregando a bancada".
        case carregando
        case conteudo
        /// Falha sem nada salvo: "Não foi possível carregar a bancada." + "Tentar de novo".
        case erro(AppError)
    }

    /// Situação da busca. `inativa` = conteúdo normal da aba (campo vazio ou com menos de 2 caracteres).
    public enum StatusBusca: Sendable, Equatable {
        case inativa
        /// Indicador "Buscando" (durante o debounce e a chamada).
        case buscando
        /// Resposta da busca; lista vazia = "Ninguém encontrado para …".
        case resultados([PessoaComPresenca])
        /// "Não foi possível buscar." + "Tentar de novo".
        case erro(AppError)
    }

    public struct State: Equatable {
        public var uf: String
        /// Segmentado Câmara/Senado; só na sessão (volta para Câmara ao reabrir o app).
        public var casa: Casa = .camara
        /// Bancada da UF e casa atuais (o card mostra as 3 primeiras e o total).
        public var bancada: Bancada?
        public var statusBancada: StatusBancada = .carregando
        /// O card mostra o que estava salvo no aparelho (a rede ainda não confirmou, ou falhou).
        public var doCache = false
        /// Cache na tela e a rede falhou: aviso "Mostrando dados salvos".
        public var mostrandoDadosSalvos = false
        /// Texto do campo de busca, como foi digitado.
        public var termo = ""
        public var busca: StatusBusca = .inativa
        /// Sheet "Seu estado" aberta.
        public var escolhendoUF = false

        public init(uf: String) {
            self.uf = uf
        }

        /// Com termo de busca válido, o conteúdo abaixo do cabeçalho vira a lista de resultados.
        public var buscaAtiva: Bool { busca != .inativa }
    }

    public enum Action: Sendable, Equatable {
        /// A aba apareceu: registra a tela e carrega a bancada se a carga anterior não terminou.
        case apareceu
        case puxouParaAtualizar
        /// "Tentar de novo" do card sem cache.
        case tocouTentarDeNovo
        /// Segmentado Câmara/Senado (idempotente).
        case tocouCasa(Casa)
        case tocouMudarUF
        /// Escolheu uma UF na sheet: salva, fecha, recarrega e anuncia. A mesma UF só fecha.
        case escolheuUF(String)
        /// Sheet fechada sem escolher (Fechar ou gesto).
        case fechouSeletorUF
        /// Texto novo no campo de busca (debounce de 300 ms).
        case digitou(String)
        /// Botão (x) "Limpar busca".
        case limpouBusca
        /// "Tentar de novo" da busca que falhou.
        case tocouTentarDeNovoBusca
        case tocouPessoa(Pessoa.ID, origem: OrigemPerfilExplorar)
        /// "Ver os 12 deputados da Paraíba".
        case tocouVerTodos
        /// Card "E o vereador? E o deputado estadual?": troca para a aba Entenda.
        case tocouEntenda
        case tocouTema(TemaExplorar)
        case tocouLista(ListaExplorar)
    }

    /// Debounce da busca (contrato).
    public static let debouncePadrao: Duration = .milliseconds(300)
    /// Mínimo de caracteres (sem espaços nas pontas) para buscar.
    public static let minimoBusca = 2
    /// Quantas pessoas o card da bancada mostra.
    public static let pessoasNoCard = 3

    public private(set) var state: State

    @ObservationIgnored private let bancadas: any BancadaRepository
    @ObservationIgnored private let buscas: any BuscaRepository
    @ObservationIgnored private let preferencia: any PreferenciaDeUF
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let navigation: AppNavigation?
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing
    @ObservationIgnored private let esperar: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let debounce: Duration

    /// A carga do `apareceu` terminou (com sucesso ou erro). Cancelada no meio, continua `false`.
    @ObservationIgnored private var cargaConcluida = false
    /// Sobe a cada carga da bancada (troca de UF/casa, refresh): só a resposta da mais recente vale.
    @ObservationIgnored private var geracaoBancada = 0
    /// Busca agendada (debounce) ou em andamento; um termo novo cancela a anterior. Cancelada quando o
    /// ViewModel sai de memória.
    @ObservationIgnored private let tarefaDaBusca = TarefaCancelavel()
    var tarefaBusca: Task<Void, Never>? {
        get { tarefaDaBusca.tarefa }
        set { tarefaDaBusca.tarefa = newValue }
    }

    /// - Parameters:
    ///   - navigation: troca de aba do card do Entenda (`nil` em previews).
    ///   - esperar: espera do debounce (testes injetam uma controlada).
    public init(
        bancadas: any BancadaRepository,
        buscas: any BuscaRepository,
        preferencia: any PreferenciaDeUF,
        router: Router,
        navigation: AppNavigation?,
        analytics: Analytics,
        announcer: any A11yAnnouncing,
        debounce: Duration = ExplorarViewModel.debouncePadrao,
        esperar: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.bancadas = bancadas
        self.buscas = buscas
        self.preferencia = preferencia
        self.router = router
        self.navigation = navigation
        self.analytics = analytics
        self.announcer = announcer
        self.debounce = debounce
        self.esperar = esperar
        state = State(uf: UnidadeFederativa.sigla(preferencia.ufSalva()) ?? UnidadeFederativa.padrao)
    }

    /// As (até) 3 primeiras pessoas da bancada, para o card.
    public var pessoasDoCard: [PessoaComPresenca] {
        Array((state.bancada?.itens ?? []).prefix(Self.pessoasNoCard))
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            analytics.track(.telaVista(.explorar))
            // A UF salva pode ter mudado fora daqui ("Apagar dados deste aparelho" na aba Você a volta ao padrão).
            let salva = UnidadeFederativa.sigla(preferencia.ufSalva()) ?? UnidadeFederativa.padrao
            if salva != state.uf {
                state.uf = salva
                cargaConcluida = false
            }
            guard !cargaConcluida else { return }
            await carregarBancada(politica: .padrao)
            if !Task.isCancelled { cargaConcluida = true }

        case .puxouParaAtualizar:
            await carregarBancada(politica: .ignorarCache)

        case .tocouTentarDeNovo:
            await carregarBancada(politica: .padrao)

        case .tocouCasa(let casa):
            guard let nova = TabSelection.change(from: state.casa, to: casa) else { return }
            state.casa = nova
            analytics.track(.explorarCasa(casa: nova.rawValue))
            await carregarBancada(politica: .padrao)

        case .tocouMudarUF:
            state.escolhendoUF = true

        case .escolheuUF(let escolhida):
            state.escolhendoUF = false
            guard let uf = UnidadeFederativa.sigla(escolhida), uf != state.uf else { return }
            preferencia.salvar(uf)
            state.uf = uf
            analytics.track(.explorarMudouUF(uf: uf))
            await carregarBancada(politica: .padrao, anunciarUF: true)

        case .fechouSeletorUF:
            state.escolhendoUF = false

        case .digitou(let texto):
            digitou(texto)

        case .limpouBusca:
            tarefaBusca?.cancel()
            tarefaBusca = nil
            state.termo = ""
            state.busca = .inativa

        case .tocouTentarDeNovoBusca:
            guard case .erro = state.busca else { return }
            agendarBusca(Self.termoValido(state.termo), espera: false)

        case .tocouPessoa(let id, let origem):
            analytics.track(.explorarAbriuPerfil(origem: origem))
            router.push(.perfil(id))

        case .tocouVerTodos:
            router.push(.bancada(uf: state.uf, casa: state.casa))

        case .tocouEntenda:
            navigation?.select(.entenda)

        case .tocouTema(let tema):
            router.push(.emBreve(titulo: tema.nome))

        case .tocouLista(let lista):
            router.push(.emBreve(titulo: lista.titulo))
        }
    }

    // MARK: - Bancada

    /// Cache primeiro (sem anúncio), depois a primeira página na rede. Falha com o card cheio só acende o aviso;
    /// sem nada na tela, vira o estado de erro (anunciado: o esqueleto focado sumiu).
    private func carregarBancada(politica: PoliticaRede, anunciarUF: Bool = false) async {
        geracaoBancada += 1
        let minhaGeracao = geracaoBancada
        let (uf, casa) = (state.uf, state.casa)

        if state.bancada?.uf != uf || state.bancada?.casa != casa {
            // Outra UF/casa: o card da anterior sai da tela.
            state.bancada = nil
            state.doCache = false
            state.mostrandoDadosSalvos = false
            state.statusBancada = .carregando
            if let salva = await bancadas.bancadaSalva(uf: uf, casa: casa), minhaGeracao == geracaoBancada {
                state.bancada = salva
                state.doCache = true
                state.statusBancada = .conteudo
            }
        }
        guard minhaGeracao == geracaoBancada else { return }

        do {
            let nova = try await bancadas.buscarBancada(uf: uf, casa: casa, cursor: nil, politica: politica)
            guard minhaGeracao == geracaoBancada else { return }
            state.bancada = nova
            state.doCache = false
            state.mostrandoDadosSalvos = false
            state.statusBancada = .conteudo
            if anunciarUF { announcer.announce(ExplorarTextos.anuncioUF(uf)) }
        } catch {
            guard minhaGeracao == geracaoBancada, let erro = AppError.from(error) else { return }
            if state.bancada != nil {
                // Card com o salvo: aviso discreto (um elemento), sem virar erro.
                state.mostrandoDadosSalvos = state.doCache
                if anunciarUF { announcer.announce(ExplorarTextos.anuncioUF(uf)) }
            } else {
                state.statusBancada = .erro(erro)
                announcer.announce(L10n.tr("explorar.bancada.erro"))
            }
        }
    }

    // MARK: - Busca

    private func digitou(_ texto: String) {
        guard texto != state.termo else { return }
        state.termo = texto
        let termo = Self.termoValido(texto)
        guard termo.count >= Self.minimoBusca else {
            tarefaBusca?.cancel()
            tarefaBusca = nil
            state.busca = .inativa
            return
        }
        agendarBusca(termo, espera: true)
    }

    /// Cancela a busca anterior e agenda a nova (com o debounce, ou já, no "Tentar de novo").
    private func agendarBusca(_ termo: String, espera: Bool) {
        tarefaBusca?.cancel()
        state.busca = .buscando
        let debounce = debounce
        let esperar = esperar
        tarefaBusca = Task { [weak self] in
            if espera {
                do { try await esperar(debounce) } catch { return }
            }
            guard !Task.isCancelled else { return }
            await self?.buscar(termo)
        }
    }

    private func buscar(_ termo: String) async {
        do {
            let itens = try await buscas.buscar(termo)
            guard !Task.isCancelled, Self.termoValido(state.termo) == termo else { return }
            state.busca = .resultados(itens)
            // Nunca o termo: só o tamanho dele e o número de resultados.
            analytics.track(.explorarBusca(tamanhoTermo: termo.count, resultados: itens.count))
            announcer.announce(ExplorarTextos.anuncioResultados(itens.count))
        } catch {
            guard !Task.isCancelled, Self.termoValido(state.termo) == termo, let erro = AppError.from(error) else { return }
            state.busca = .erro(erro)
            announcer.announce(L10n.tr("explorar.busca.erro"))
        }
    }

    static func termoValido(_ texto: String) -> String {
        texto.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Guarda uma `Task` e a cancela quando sai de memória (o `deinit` de um ViewModel `@MainActor` não é isolado).
final class TarefaCancelavel {
    var tarefa: Task<Void, Never>?

    deinit {
        tarefa?.cancel()
    }
}
