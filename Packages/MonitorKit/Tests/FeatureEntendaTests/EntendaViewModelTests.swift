import Analytics
import DesignSystem
import Domain
@testable import FeatureEntenda
import Foundation
import Routing
import Testing
import TestSupport

/// Anunciador espião: guarda o que iria para o VoiceOver.
@MainActor
final class SpyAnnouncer: A11yAnnouncing {
    private(set) var mensagens: [String] = []
    func announce(_ message: String) { mensagens.append(message) }
}

/// Monta o `EntendaViewModel` com dublês.
@MainActor
struct CenarioEntenda {
    let repository: FakeEntendaRepository
    let preferencia: FakePreferenciaDeUF
    let router = Router()
    let navigation = AppNavigation(selectedTab: .entenda)
    let analytics = SpyAnalyticsSink()
    let announcer = SpyAnnouncer()
    let viewModel: EntendaViewModel

    init(
        uf: String? = nil,
        salvo: Entenda? = nil,
        rede: Result<Entenda, AppError> = .success(ExemplosDeDominio.entenda())
    ) {
        repository = FakeEntendaRepository(salvo: salvo, rede: rede)
        preferencia = FakePreferenciaDeUF(uf: uf)
        viewModel = EntendaViewModel(
            repository: repository,
            preferencia: preferencia,
            router: router,
            navigation: navigation,
            analytics: Analytics(sinks: [analytics]),
            announcer: announcer
        )
    }

    var nomesDosEventos: [String] { analytics.events.map(\.name) }
}

@MainActor
@Suite("EntendaViewModel")
struct EntendaViewModelTests {
    // MARK: - Carregar

    @Test("Abre em Federal, carregando → conteúdo da rede; tela_vista(entenda); cards na ordem Executivo → Judiciário")
    func carregar() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        #expect(vm.state.esfera == .federal)
        #expect(vm.state.status == .carregando)

        await vm.send(.apareceu)

        #expect(vm.state.status == .conteudo)
        #expect(!vm.state.doCache)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(vm.cartoes.map(\.poder) == [.executivo, .legislativo, .judiciario])
        #expect(vm.cartoes.first?.nome == "Presidência da República")
        #expect(vm.contexto == "Brasil. É o nível que o Monitor acompanha: Câmara e Senado.")
        #expect(vm.esferaAtual?.mito?.pergunta == "Deputado federal traz dinheiro para a cidade?")
        #expect(vm.state.conteudo?.leituras.map(\.id) == ["direitos-e-deveres", "lei-de-acesso", "quem-resolve"])
        #expect(cenario.analytics.events == [.telaVista(.entenda)])
        #expect(await cenario.repository.chamadas == [.padrao])
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Cache válido aparece antes da rede (sem esqueleto); a rede substitui e apaga o 'do cache'")
    func cachePrimeiro() async {
        let salvo = ExemplosDeDominio.entenda(linkLegislativoFederal: nil)
        let cenario = CenarioEntenda(salvo: salvo)
        let portao = Portao()
        await cenario.repository.segurarProximas(em: portao)
        let vm = cenario.viewModel

        let carga = Task { await vm.send(.apareceu) }
        await esperar { await portao.chegadas == 1 }
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.doCache)
        #expect(vm.cartoes[1].linkExplorar == nil)

        await portao.abrir()
        await carga.value
        #expect(!vm.state.doCache)
        #expect(vm.cartoes[1].linkExplorar == "Ver a bancada do seu estado")
    }

    @Test("Aparecer de novo registra a tela, mas não recarrega (revalida só ao abrir)")
    func apareceuDeNovo() async {
        let cenario = CenarioEntenda()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.nomesDosEventos == ["tela_vista", "tela_vista"])
        #expect(await cenario.repository.chamadas == [.padrao])
    }

    @Test("Puxar para atualizar vai à rede ignorando o cache HTTP")
    func puxarParaAtualizar() async {
        let cenario = CenarioEntenda()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.puxouParaAtualizar)
        #expect(await cenario.repository.chamadas == [.padrao, .ignorarCache])
    }

    // MARK: - Esfera

    @Test("Trocar esfera é idempotente: a mesma não muda nada; outra troca os cards e registra entenda_esfera uma vez")
    func trocarEsfera() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)

        await vm.send(.tocouEsfera(.federal))
        #expect(vm.state.esfera == .federal)
        #expect(cenario.nomesDosEventos == ["tela_vista"])

        await vm.send(.tocouEsfera(.municipal))
        #expect(vm.state.esfera == .municipal)
        #expect(vm.cartoes.map(\.nome) == ["Prefeitura", "Câmara Municipal", "Não existe Judiciário municipal"])
        #expect(vm.cartoes.last?.existe == false)
        #expect(vm.contexto == "Sua cidade. Aqui é para entender e saber onde cobrar.")
        #expect(vm.esferaAtual?.mito?.pergunta == "Vereador pode tapar o buraco da minha rua?")

        await vm.send(.tocouEsfera(.municipal))
        #expect(cenario.analytics.events == [.telaVista(.entenda), .entendaEsfera(esfera: "municipal")])
        // Trocar de esfera não vai à rede nem anuncia (o foco fica no segmentado; o leitor ouve a seleção).
        #expect(await cenario.repository.chamadas == [.padrao])
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("A esfera fica na sessão: recarregar o conteúdo não volta para Federal")
    func esferaNaSessao() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouEsfera(.estadual))
        await vm.send(.puxouParaAtualizar)
        await vm.send(.apareceu)
        #expect(vm.state.esfera == .estadual)
    }

    // MARK: - Contexto estadual

    @Test("Estadual usa a UF do Explorar (explorar_uf): 'Paraíba.' / 'Pernambuco.'")
    func ufNoContextoEstadual() async {
        let cenario = CenarioEntenda(uf: "PE")
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouEsfera(.estadual))
        #expect(vm.state.uf == "PE")
        #expect(vm.onde == "Pernambuco")
        #expect(vm.contexto == "Pernambuco. Aqui é para entender e saber onde cobrar.")

        // Mudou a UF no Explorar: a próxima aparição relê.
        cenario.preferencia.salvar("PB")
        await vm.send(.apareceu)
        #expect(vm.contexto == "Paraíba. Aqui é para entender e saber onde cobrar.")
    }

    @Test("Sem UF válida no aparelho, o estadual diz 'Seu estado.'")
    func semUF() async {
        let cenario = CenarioEntenda(uf: "XX")
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouEsfera(.estadual))
        #expect(vm.state.uf == nil)
        #expect(vm.contexto == "Seu estado. Aqui é para entender e saber onde cobrar.")
    }

    @Test("Primeira abertura sem nunca ter escolhido UF: a mesma UF padrão do Explorar (Paraíba)")
    func ufPadrao() async {
        let cenario = CenarioEntenda()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.tocouEsfera(.estadual))
        #expect(cenario.viewModel.onde == "Paraíba")
    }

    // MARK: - Erro, retry e cache

    @Test("Erro sem cache: estado de erro anunciado; 'Tentar de novo' carrega e mostra o conteúdo")
    func erroERetry() async {
        let cenario = CenarioEntenda(rede: .failure(.servidorIndisponivel))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.status == .erro(.servidorIndisponivel))
        #expect(vm.cartoes.isEmpty)
        #expect(cenario.announcer.mensagens == ["Não foi possível carregar o Entenda."])

        await cenario.repository.responder(.success(ExemplosDeDominio.entenda()))
        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.status == .conteudo)
        #expect(vm.cartoes.count == 3)
        #expect(await cenario.repository.chamadas == [.padrao, .padrao])
        #expect(cenario.announcer.mensagens.count == 1)
    }

    @Test("Offline com cache: mostra o salvo com o aviso 'Mostrando dados salvos', sem erro nem anúncio")
    func offlineComCache() async {
        let cenario = CenarioEntenda(salvo: ExemplosDeDominio.entenda(), rede: .failure(.semConexao))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.doCache)
        #expect(vm.state.mostrandoDadosSalvos)
        #expect(vm.cartoes.count == 3)
        #expect(cenario.announcer.mensagens.isEmpty)

        // A rede volta: o aviso some.
        await cenario.repository.responder(.success(ExemplosDeDominio.entenda()))
        await vm.send(.puxouParaAtualizar)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(!vm.state.doCache)
    }

    @Test("Conteúdo da rede na tela e o refresh falha: continua o conteúdo, sem virar erro")
    func refreshFalhaComConteudo() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await cenario.repository.responder(.failure(.semConexao))
        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.status == .conteudo)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    // MARK: - Tolerância

    @Test("Bloco de tipo desconhecido é ignorado; os outros ficam na ordem")
    func blocoDesconhecido() async {
        let entenda = ExemplosDeDominio.entenda(extrasNoExecutivoFederal: [
            BlocoPoder(tipo: .desconhecido("artigo"), texto: "Art. 84 da Constituição"),
        ])
        let cenario = CenarioEntenda(rede: .success(entenda))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        let executivo = try? #require(vm.cartoes.first)
        #expect(executivo?.blocos.map(\.tipo) == [.faz, .naoFaz, .deve, .vocePode])
        #expect(executivo?.blocos.contains { $0.texto.contains("Art. 84") } == false)
        #expect(executivo?.blocosAbertos.map(\.tipo) == [.faz, .naoFaz])
        #expect(executivo?.blocosNaCaixa.map(\.tipo) == [.deve, .vocePode])
    }

    @Test("Link com destino desconhecido não aparece")
    func linkDesconhecido() async {
        let entenda = ExemplosDeDominio.entenda(linkLegislativoFederal: LinkPoder(destino: .desconhecido("participe"), texto: "Participe"))
        let cenario = CenarioEntenda(rede: .success(entenda))
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.cartoes.allSatisfy { $0.linkExplorar == nil })
    }

    // MARK: - Navegação

    @Test("Link do card troca para a aba Explorar sem empilhar nada; entenda_foi_explorar")
    func linkParaExplorar() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouLinkDoPoder(.legislativo))
        #expect(cenario.navigation.selectedTab == .explorar)
        #expect(cenario.router.path.isEmpty)
        #expect(cenario.navigation.router(for: .explorar).path.isEmpty)
        #expect(cenario.analytics.events.last == .entendaFoiExplorar)
    }

    @Test("Linha 'Para saber mais' empilha a leitura; entenda_leitura(id)")
    func abrirLeitura() async {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouLeitura("lei-de-acesso"))
        #expect(cenario.router.path == [.leitura(id: "lei-de-acesso")])
        #expect(cenario.analytics.events.last == .entendaLeitura(id: "lei-de-acesso"))
        #expect(cenario.analytics.events.last?.parameters == ["id": "lei-de-acesso"])
    }

    @Test("Deep link entenda/municipal: o pedido chega pela AppNavigation, a aba aplica e consome")
    func deepLinkDeEsfera() async throws {
        let cenario = CenarioEntenda()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        let url = try #require(URL(string: "monitorcidadao://entenda/municipal"))
        #expect(cenario.navigation.open(url: url))
        #expect(vm.esferaPedida == .municipal)

        await vm.send(.recebeuEsferaDoLink(.municipal))
        #expect(vm.state.esfera == .municipal)
        #expect(vm.esferaPedida == nil)
        // Não é toque do usuário: não registra entenda_esfera.
        #expect(!cenario.nomesDosEventos.contains("entenda_esfera"))
    }

    // MARK: - Apoio

    private func esperar(_ condicao: @escaping () async -> Bool) async {
        for _ in 0..<500 {
            if await condicao() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("condição não aconteceu")
    }
}

@MainActor
@Suite("LeituraViewModel")
struct LeituraViewModelTests {
    @Test("Carrega a leitura da rede")
    func carregar() async {
        let repository = FakeEntendaRepository()
        let announcer = SpyAnnouncer()
        let vm = LeituraViewModel(id: "lei-de-acesso", repository: repository, announcer: announcer)
        #expect(vm.state.status == .carregando)
        await vm.send(.apareceu)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.leitura?.id == "lei-de-acesso")
        #expect(await repository.chamadasLeitura == ["lei-de-acesso"])
        await vm.send(.apareceu)
        #expect(await repository.chamadasLeitura == ["lei-de-acesso"])
    }

    @Test("Id inexistente: erro 'não disponível' anunciado, sem 'Tentar de novo'")
    func naoEncontrada() async {
        let repository = FakeEntendaRepository(redeLeituras: ["xyz": .failure(.naoEncontrado)])
        let announcer = SpyAnnouncer()
        let vm = LeituraViewModel(id: "xyz", repository: repository, announcer: announcer)
        await vm.send(.apareceu)
        #expect(vm.state.status == .erro(.naoEncontrado))
        #expect(!AppError.naoEncontrado.permiteTentarDeNovo)
        #expect(announcer.mensagens == ["Esta leitura não está disponível."])
    }

    @Test("Falha de rede sem cache: erro com 'Tentar de novo'; o retry carrega")
    func erroERetry() async {
        let repository = FakeEntendaRepository(redeLeituras: ["lei-de-acesso": .failure(.semConexao)])
        let announcer = SpyAnnouncer()
        let vm = LeituraViewModel(id: "lei-de-acesso", repository: repository, announcer: announcer)
        await vm.send(.apareceu)
        #expect(vm.state.status == .erro(.semConexao))
        #expect(announcer.mensagens == ["Não foi possível carregar esta leitura."])
        await repository.responderLeitura("lei-de-acesso", .success(ExemplosDeDominio.leitura()))
        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.status == .conteudo)
    }

    @Test("Offline com a leitura salva: mostra o salvo com o aviso")
    func offlineComCache() async {
        let repository = FakeEntendaRepository(
            leiturasSalvas: [ExemplosDeDominio.leitura()], redeLeituras: ["lei-de-acesso": .failure(.semConexao)]
        )
        let vm = LeituraViewModel(id: "lei-de-acesso", repository: repository, announcer: SpyAnnouncer())
        await vm.send(.apareceu)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.mostrandoDadosSalvos)
    }
}

@Suite("EntendaTextos")
struct EntendaTextosTests {
    @Test("Cabeçalho do card, bloco, mito e letra decorativa")
    func textos() {
        let cartao = CartaoDoPoder(ExemplosDeDominio.poder(.judiciario, nome: "Não existe Judiciário municipal", existe: false))
        #expect(EntendaTextos.cabecalho(cartao) == "Judiciário: Não existe Judiciário municipal")
        #expect(EntendaTextos.bloco(BlocoPoder(tipo: .naoFaz, texto: "Executar obras.")) == "Não faz: Executar obras.")
        #expect(EntendaTextos.bloco(BlocoPoder(tipo: .deve, texto: "Prestar contas.")) == "Tem o dever de: Prestar contas.")
        #expect(EntendaTextos.mito(Mito(pergunta: "Vereador pode tapar o buraco da minha rua?", resposta: "")) ==
            "Mito ou verdade? Vereador pode tapar o buraco da minha rua?")
        #expect(Poder.allCases.map(EntendaTextos.letra) == ["E", "L", "J"])
        #expect(Esfera.allCases.map(EntendaTextos.esfera) == ["Federal", "Estadual", "Municipal"])
    }

    @Test("Fonte da leitura e data por extenso")
    func leitura() throws {
        #expect(LeituraTextos.fonte("Constituição Federal") == "Abre fora do app: Constituição Federal")
        let data = try #require(ISO8601DateFormatter().date(from: "2027-03-12T18:40:00-03:00"))
        #expect(LeituraTextos.atualizado(data) == "Atualizado em 12 de março de 2027")
    }
}
