import Analytics
import DesignSystem
import Domain
import FeatureFlags
import Foundation
import Observation
import Routing

/// Tela de Perfil: fluxo em mão única (`state` + `send(action)`), mesmas ações no Android.
///
/// - Perfil: `ObterPerfil` (cache primeiro, revalida na rede).
/// - Posts: `Paginator<Post>` (o `CursorPaginator` do Data, recebido pela factory).
/// - Seguir: `SeguirPessoa` (otimista; reversão com anúncio, a11y-nativo §10).
/// - Navegação: só pelo `Router` da aba.
///
/// `send` é `async` e termina quando o efeito da ação termina: a View chama de `.task`/`.refreshable`
/// (cancelamento estruturado) ou de um `Task` nos toques; os testes esperam o resultado.
@MainActor @Observable
public final class PerfilViewModel {
    /// Segmentado "Resumo | Em números".
    public enum Segmento: String, Sendable, Hashable, CaseIterable {
        case resumo
        /// "Em números". O valor bruto continua `numeros` (parâmetro do evento `trocou_segmento`).
        case emNumeros = "numeros"
    }

    /// Chips de seção do perfil. `posts` e `dinheiro` (atrás da flag `mostraDinheiro`) têm conteúdo; as outras
    /// mostram "Em breve". É o `PerfilSecao` do Routing (a rota e o deep link levam a seção inicial).
    public typealias Secao = PerfilSecao

    public struct State: Equatable {
        public var pessoa: Pessoa?
        public var posts: [Post] = []
        /// Primeira carga sem nada salvo: esqueleto "Carregando perfil".
        public var carregando = true
        /// Falha sem nada salvo: tela de erro com "Tentar de novo".
        public var erro: AppError?
        /// Cache na tela enquanto a rede responde (sem anúncio).
        public var revalidando = false
        /// Cache na tela e a rede falhou: aviso "Mostrando dados salvos".
        public var mostrandoDadosSalvos = false
        public var seguindo = false
        public var segmento: Segmento = .resumo
        public var secao: Secao = .posts
        /// Situação da lista de posts (a View converte no rodapé carregando / erro / fim).
        public var paginacao: StatusPagina = .ocioso
        /// Pull-to-refresh em andamento.
        public var atualizando = false
        // Feature flags lidas na criação da tela.
        public var mostraEmNumeros = true
        public var mostraAlertas = true
        public var mostraExplicacao = true
        /// Seção Dinheiro (flag `mostraDinheiro`); desligada = chip Dinheiro em "Em breve".
        public var mostraDinheiro = true
    }

    public enum Action: Sendable, Equatable {
        /// A tela apareceu. Carrega só se a carga anterior não terminou (a primeira vez, ou a tela saiu
        /// antes da resposta e a `.task` foi cancelada); com a carga concluída, aparecer de novo não recarrega.
        case apareceu
        /// Um post ficou visível: pede a próxima página se estiver perto do fim.
        case chegouPerto(Post.ID)
        case tocouSeguir
        /// "Ver explicação" de um post.
        case tocouPost(Post.ID)
        case puxouParaAtualizar
        /// "Tentar de novo" da tela de erro (sem cache).
        case tocouTentarDeNovo
        /// "Tentar de novo" do rodapé da lista (erro de página).
        case tocouTentarDeNovoPagina
        case tocouSegmento(Segmento)
        case tocouSecao(Secao)
        case tocouAlertas
        case tocouCompartilhar
        case tocouVoltar
    }

    public let pessoaID: Pessoa.ID

    @ObservationIgnored private let obterPerfil: ObterPerfil
    @ObservationIgnored private let seguir: SeguirPessoa
    @ObservationIgnored private let seguindoRepository: any SeguindoRepository
    @ObservationIgnored private let posts: any Paginator<Post>
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let analytics: Analytics
    @ObservationIgnored private let announcer: any A11yAnnouncing
    @ObservationIgnored private let makeDinheiro: (@MainActor (Pessoa.ID) -> DinheiroViewModel)?

    /// ViewModel filho da seção Dinheiro: criado na primeira seleção do chip (ou já no init, pelo deep link) e
    /// mantido enquanto este Perfil existir (trocar de seção e voltar não recarrega).
    public private(set) var dinheiro: DinheiroViewModel?

    /// Parte do estado que não vem da lista paginada.
    private var base = State()
    /// A carga do `apareceu` terminou (com sucesso ou erro). Cancelada no meio, continua `false`.
    @ObservationIgnored private var cargaConcluida = false
    @ObservationIgnored private var telaVistaRegistrada = false
    /// Sobe a cada carga do perfil: só o fluxo da carga mais recente muda a tela (refresh durante a
    /// primeira carga, "Tentar de novo" seguido de refresh).
    @ObservationIgnored private var geracaoCarga = 0
    /// Sobe a cada toque em Seguir: só o resultado do toque mais recente vale na tela.
    @ObservationIgnored private var toqueSeguir = 0
    /// Envios de Seguir em andamento: enquanto houver algum, a emissão do banco não sobrescreve a tela
    /// (o botão já mostra o estado otimista do toque mais recente).
    @ObservationIgnored private var enviosSeguir = 0
    /// Observação de `observarSeguindo(id)` (D-09), viva enquanto o ViewModel existir.
    @ObservationIgnored private let observacaoSeguindo = TarefaDaTela()

    public init(
        pessoaID: Pessoa.ID,
        obterPerfil: ObterPerfil,
        seguir: SeguirPessoa,
        seguindoRepository: any SeguindoRepository,
        posts: any Paginator<Post>,
        router: Router,
        analytics: Analytics,
        featureFlags: any FeatureFlags,
        announcer: any A11yAnnouncing,
        secaoInicial: Secao = .posts,
        modoDados: Bool = false,
        makeDinheiro: (@MainActor (Pessoa.ID) -> DinheiroViewModel)? = nil
    ) {
        self.pessoaID = pessoaID
        self.obterPerfil = obterPerfil
        self.seguir = seguir
        self.seguindoRepository = seguindoRepository
        self.posts = posts
        self.router = router
        self.analytics = analytics
        self.announcer = announcer
        self.makeDinheiro = makeDinheiro
        base.mostraEmNumeros = featureFlags.isEnabled(.perfilEmNumeros)
        base.mostraAlertas = featureFlags.isEnabled(.alertas)
        base.mostraExplicacao = featureFlags.isEnabled(.explicacaoDoPost)
        base.mostraDinheiro = featureFlags.isEnabled(.mostraDinheiro) && makeDinheiro != nil
        // Modo dados (aba Você): abre já em "Em números" se a flag deixar. Trocar o segmento aqui não muda a preferência.
        base.segmento = modoDados && base.mostraEmNumeros ? .emNumeros : .resumo
        // Deep link `…/perfil/{id}/dinheiro`: abre já na seção (sem anúncio, sem foco forçado, sem `trocou_secao`).
        base.secao = secaoInicial
        criarDinheiroSePreciso()
    }

    /// Estado da tela: o do perfil mais o da lista paginada (lido ao vivo, então a View acompanha os dois).
    public var state: State {
        var state = base
        let lista = posts.state
        state.posts = lista.itens
        state.paginacao = lista.status
        state.atualizando = base.atualizando || lista.atualizando
        return state
    }

    /// Sheet aberta na aba agora (a View devolve o foco ao gatilho quando ela fecha, a11y-nativo §4).
    public var sheetAberta: Sheet? { router.sheet }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            guard !cargaConcluida else { return }
            if !telaVistaRegistrada {
                telaVistaRegistrada = true
                analytics.track(.telaVista(.perfil))
            }
            observarSeguindo()
            await carregar(forcarRede: false)
            // Tela saiu antes da resposta (troca de aba, push): a `.task` foi cancelada e o fluxo terminou
            // sem resultado. A próxima aparição carrega de novo (o Paginator também volta a aceitar `loadFirst`).
            if !Task.isCancelled { cargaConcluida = true }

        case .chegouPerto(let id):
            await posts.loadNextIfNeeded(atual: id)

        case .tocouSeguir:
            await alternarSeguir()

        case .tocouPost(let id):
            analytics.track(.abriuExplicacao(postID: id.rawValue))
            router.push(.post(id))

        case .puxouParaAtualizar:
            base.atualizando = true
            if base.secao == .dinheiro, let dinheiro {
                // Com Dinheiro selecionado: revalida pessoa e dinheiro, não os posts.
                async let secao: Void = dinheiro.send(.puxouParaAtualizar)
                await carregar(forcarRede: true, incluirPosts: false)
                await secao
            } else {
                await carregar(forcarRede: true)
            }
            base.atualizando = false

        case .tocouTentarDeNovo:
            await carregar(forcarRede: false)

        case .tocouTentarDeNovoPagina:
            await posts.retry()

        case .tocouSegmento(let segmento):
            // Idempotente (a11y-nativo §5): tocar no segmento já selecionado não muda nada.
            guard let novo = TabSelection.change(from: base.segmento, to: segmento) else { return }
            base.segmento = novo
            analytics.track(.trocouSegmento(tela: .perfil, segmento: novo.rawValue))

        case .tocouSecao(let secao):
            guard let nova = TabSelection.change(from: base.secao, to: secao) else { return }
            base.secao = nova
            criarDinheiroSePreciso()
            analytics.track(.trocouSecao(tela: .perfil, secao: nova.rawValue))

        case .tocouAlertas:
            analytics.track(.abriuAlertas(pessoaID: pessoaID.rawValue))
            router.present(.alertas(pessoaID))

        case .tocouCompartilhar:
            analytics.track(.compartilhouPerfil(pessoaID: pessoaID.rawValue))
            router.present(.compartilharPerfil(pessoaID))

        case .tocouVoltar:
            router.pop()
        }
    }

    // MARK: - Carga

    /// Lazy: nada da seção Dinheiro é criado (nem pedido) antes de ela abrir.
    private func criarDinheiroSePreciso() {
        guard base.secao == .dinheiro, base.mostraDinheiro, dinheiro == nil, let makeDinheiro else { return }
        dinheiro = makeDinheiro(pessoaID)
    }

    /// Perfil, posts e "estou seguindo?" em paralelo.
    private func carregar(forcarRede: Bool, incluirPosts: Bool = true) async {
        geracaoCarga += 1
        let minhaGeracao = geracaoCarga
        async let lista: Void = incluirPosts ? carregarLista(forcarRede: forcarRede) : ()
        async let seguindo: Void = carregarSeguindo()
        for await resultado in obterPerfil(pessoaID, forcarRede: forcarRede) {
            // Uma carga mais nova começou: o resultado desta ficou velho (sair do laço cancela a revalidação).
            guard minhaGeracao == geracaoCarga else { break }
            aplicar(resultado)
        }
        _ = await (lista, seguindo)
    }

    private func carregarLista(forcarRede: Bool) async {
        if forcarRede {
            await posts.refresh()
        } else if posts.state.erro != nil || posts.state.erroRevalidacao != nil {
            await posts.retry()
        } else {
            await posts.loadFirst()
        }
    }

    private func carregarSeguindo() async {
        let toqueAntes = toqueSeguir
        guard let seguindo = try? await seguindoRepository.estaSeguindo(pessoaID), toqueAntes == toqueSeguir,
              enviosSeguir == 0 else { return }
        base.seguindo = seguindo
    }

    /// Acompanha "estou seguindo?" no banco (outra tela, reenvio da fila, reversão). Começa na primeira aparição.
    private func observarSeguindo() {
        guard observacaoSeguindo.tarefa == nil else { return }
        let fluxo = seguindoRepository.observarSeguindo(pessoaID)
        observacaoSeguindo.tarefa = Task { [weak self] in
            for await seguindo in fluxo {
                guard let self else { return }
                // Toque em andamento: vale o estado otimista do toque mais recente até ele terminar.
                if enviosSeguir == 0 { base.seguindo = seguindo }
            }
        }
    }

    private func aplicar(_ resultado: PerfilCarregado) {
        let estavaCarregando = base.carregando
        if let pessoa = resultado.pessoa { base.pessoa = pessoa }
        let temPessoa = base.pessoa != nil
        base.carregando = !temPessoa && resultado.revalidando
        base.erro = temPessoa ? nil : resultado.erro
        base.revalidando = temPessoa && resultado.revalidando
        // Com algo na tela e a rede falhando, o que está visível é o salvo.
        base.mostrandoDadosSalvos = temPessoa && resultado.erro != nil
        // Esqueleto → erro: o foco estava em "Carregando perfil", que sumiu. Quem usa leitor de tela ouve
        // o motivo (a11y-nativo §10: anúncio só em transição de estado).
        if estavaCarregando, let erro = base.erro {
            announcer.announce(PerfilTextos.mensagem(erro))
        }
    }

    // MARK: - Seguir

    /// Otimista: o botão muda na hora; se o servidor recusar, volta e o leitor de tela ouve o porquê.
    /// Tocar Seguir não anuncia (o foco fica no botão e o estado novo do toggle já é falado).
    private func alternarSeguir() async {
        guard let pessoa = base.pessoa else { return }
        let desejado = !base.seguindo
        base.seguindo = desejado
        toqueSeguir += 1
        enviosSeguir += 1
        let meuToque = toqueSeguir

        let resultado = await seguir(pessoa.resumida, seguir: desejado)
        enviosSeguir -= 1
        guard meuToque == toqueSeguir else { return }   // outro toque veio depois: vale o dele
        base.seguindo = resultado.seguindo

        switch resultado {
        case .confirmado(let seguindo), .pendente(let seguindo):
            analytics.track(seguindo ? .seguiu(pessoaID: pessoaID.rawValue) : .deixouDeSeguir(pessoaID: pessoaID.rawValue))
        case .revertido:
            analytics.track(.falhaAoSeguir(pessoaID: pessoaID.rawValue))
            announcer.announce(FormatoSeguir.mensagemDeReversao(nome: pessoa.nome, queriaSeguir: desejado))
        }
    }
}

/// Guarda uma `Task` e a cancela quando é liberado (junto com o ViewModel que a criou).
final class TarefaDaTela {
    var tarefa: Task<Void, Never>?

    deinit {
        tarefa?.cancel()
    }
}
