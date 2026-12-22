import Analytics
import DesignSystem
import Domain
@testable import FeaturePerfil
import FeatureFlags
import Routing
import Testing
import TestSupport

/// Anunciador espião: guarda o que iria para o VoiceOver.
@MainActor
final class SpyAnnouncer: A11yAnnouncing {
    private(set) var mensagens: [String] = []
    func announce(_ message: String) { mensagens.append(message) }
}

/// Monta o ViewModel com dublês e expõe cada um para o teste conferir.
@MainActor
struct Cenario {
    let pessoas: FakePessoaRepository
    let seguindo: FakeSeguindoRepository
    let lista: FakePaginator<Post>
    let router = Router()
    let analytics = SpyAnalyticsSink()
    let announcer = SpyAnnouncer()
    let viewModel: PerfilViewModel

    static let ana = ExemplosDeDominio.pessoa()

    /// 3 páginas de 4 posts (como a fixture `posts_cam-1001_p1…p3`).
    static func paginas(_ quantas: Int = 3, porPagina: Int = 4) -> [[Post]] {
        (0..<quantas).map { pagina in (1...porPagina).map { ExemplosDeDominio.post(pagina * porPagina + $0) } }
    }

    init(
        salva: Pessoa? = nil,
        rede: Result<Pessoa, AppError> = .success(Cenario.ana),
        seguindo: FakeSeguindoRepository = FakeSeguindoRepository(),
        paginas: [[Post]] = Cenario.paginas(),
        flags: [FeatureFlag: Bool] = [:],
        modoDados: Bool = false
    ) {
        pessoas = FakePessoaRepository(salva: salva, rede: rede)
        self.seguindo = seguindo
        lista = FakePaginator(paginas: paginas)
        viewModel = PerfilViewModel(
            pessoaID: Cenario.ana.id,
            obterPerfil: ObterPerfil(repository: pessoas),
            seguir: SeguirPessoa(repository: seguindo),
            seguindoRepository: seguindo,
            posts: lista,
            router: router,
            analytics: Analytics(sinks: [analytics]),
            featureFlags: LocalFeatureFlags(overrides: flags),
            announcer: announcer,
            modoDados: modoDados
        )
    }
}

@MainActor
@Suite("PerfilViewModel")
struct PerfilViewModelTests {
    // MARK: - Carregar

    @Test("Carregar sem cache: esqueleto, depois pessoa, primeira página e estado de Seguir")
    func carregar() async {
        let cenario = Cenario(seguindo: FakeSeguindoRepository(seguindo: [ExemplosDeDominio.ana]))
        let vm = cenario.viewModel
        #expect(vm.state.carregando)
        #expect(vm.state.pessoa == nil)

        await vm.send(.apareceu)

        #expect(vm.state.pessoa == Cenario.ana)
        #expect(!vm.state.carregando)
        #expect(vm.state.erro == nil)
        #expect(!vm.state.revalidando)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(vm.state.posts.map(\.id) == Cenario.paginas()[0].map(\.id))
        #expect(vm.state.paginacao == .ocioso)
        #expect(vm.state.seguindo)
        #expect(cenario.analytics.events == [.telaVista(.perfil)])
    }

    @Test("Aparecer de novo (voltar de uma tela empilhada) não recarrega")
    func apareceuIdempotente() async {
        let cenario = Cenario()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.apareceu)
        #expect(await cenario.pessoas.politicas == [.padrao])
        #expect(cenario.lista.pedidos == [0])
    }

    @Test("Tela sai antes da resposta (task cancelada): ao aparecer de novo, carrega pessoa e primeira página")
    func apareceuCanceladoRecarrega() async throws {
        let portao = Portao()
        let cenario = Cenario()
        await cenario.pessoas.segurarProxima(em: portao)
        let vm = cenario.viewModel

        let primeira = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        primeira.cancel()   // troca de aba / push: o SwiftUI cancela a `.task`
        await primeira.value
        #expect(vm.state.pessoa == nil)
        #expect(vm.state.carregando)

        await vm.send(.apareceu)
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(!vm.state.carregando)
        #expect(vm.state.erro == nil)
        #expect(vm.state.posts.map(\.id) == Cenario.paginas()[0].map(\.id))
        #expect(await cenario.pessoas.politicas == [.padrao, .padrao])
        // A tela vista conta uma vez só.
        #expect(cenario.analytics.events == [.telaVista(.perfil)])
        await portao.abrir()
    }

    @Test("Refresh durante a primeira carga: a resposta velha que chega depois não muda a tela")
    func cargaVelhaIgnorada() async throws {
        let portao = Portao()
        let cenario = Cenario()
        await cenario.pessoas.segurarProxima(em: portao)
        let vm = cenario.viewModel

        let primeira = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)

        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(vm.state.erro == nil)
        #expect(!vm.state.mostrandoDadosSalvos)

        // A primeira carga responde depois, com erro: não pode acender "Mostrando dados salvos".
        await cenario.pessoas.responder(.failure(.semConexao))
        await portao.abrir()
        await primeira.value
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(vm.state.erro == nil)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(!vm.state.revalidando)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Cache + revalidando: mostra o salvo na hora, sem esqueleto e sem aviso")
    func cacheRevalidando() async throws {
        let portao = Portao()
        let cenario = Cenario(salva: Cenario.ana)
        await cenario.pessoas.segurarProxima(em: portao)
        let vm = cenario.viewModel

        let carga = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        try await aguardar { vm.state.pessoa != nil }
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(!vm.state.carregando)
        #expect(vm.state.revalidando)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(vm.state.erro == nil)

        await portao.abrir()
        await carga.value
        #expect(!vm.state.revalidando)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Erro sem cache: tela de erro (anunciada); Tentar de novo carrega")
    func erroSemCache() async {
        let cenario = Cenario(rede: .failure(.servidorIndisponivel))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.pessoa == nil)
        #expect(vm.state.erro == .servidorIndisponivel)
        #expect(!vm.state.carregando)
        // O esqueleto focado sumiu: o leitor de tela ouve o motivo.
        #expect(cenario.announcer.mensagens == [PerfilTextos.mensagem(.servidorIndisponivel)])
        #expect(cenario.announcer.mensagens.first?.isEmpty == false)

        await cenario.pessoas.responder(.success(Cenario.ana))
        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(vm.state.erro == nil)
    }

    @Test("Offline com cache: mostra o salvo e o aviso, sem erro de tela")
    func offlineComCache() async {
        let cenario = Cenario(salva: Cenario.ana, rede: .failure(.semConexao))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.pessoa == Cenario.ana)
        #expect(vm.state.mostrandoDadosSalvos)
        #expect(vm.state.erro == nil)
        #expect(!vm.state.carregando)
        // Com algo na tela, o aviso visível basta: nada é anunciado.
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Fontes faladas sem ponto médio")
    func fontesFaladas() {
        let fontes = ["Câmara dos Deputados", "TSE"]
        #expect(PerfilTextos.fontes(fontes) == "fontes: câmara dos deputados · tse")
        // B4: o nome acessível leva o texto original; a minúscula é só visual.
        #expect(PerfilTextos.fontesFaladas(fontes) == "Fontes: Câmara dos Deputados e TSE")
        #expect(PerfilTextos.fontesFaladas(["Câmara dos Deputados", "TSE", "Portal da Transparência"])
            == "Fontes: Câmara dos Deputados, TSE e Portal da Transparência")
    }

    @Test("Pull-to-refresh revalida a pessoa ignorando o cache e recomeça a lista")
    func puxarParaAtualizar() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.chegouPerto(vm.state.posts[vm.state.posts.count - 1].id))
        #expect(vm.state.posts.count == 8)

        await vm.send(.puxouParaAtualizar)
        #expect(await cenario.pessoas.politicas == [.padrao, .ignorarCache])
        #expect(vm.state.posts.count == 4)
        #expect(!vm.state.atualizando)
    }

    // MARK: - Paginação

    @Test("Paginar até o fim: 3 páginas, rodapé 'fim' e nenhum pedido a mais")
    func paginarAteOFim() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)

        while vm.state.paginacao != .fim {
            let tamanho = vm.state.posts.count
            await vm.send(.chegouPerto(vm.state.posts[tamanho - 1].id))
            #expect(vm.state.posts.count > tamanho)
        }

        #expect(vm.state.posts.map(\.id) == Cenario.paginas().flatMap { $0 }.map(\.id))
        #expect(cenario.lista.pedidos == [0, 1, 2])

        await vm.send(.chegouPerto(vm.state.posts[vm.state.posts.count - 1].id))
        #expect(cenario.lista.pedidos == [0, 1, 2])
        #expect(vm.state.paginacao == .fim)
    }

    @Test("Item longe do fim não pede página")
    func longeDoFim() async {
        let cenario = Cenario()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.chegouPerto(cenario.viewModel.state.posts[0].id))
        #expect(cenario.lista.pedidos == [0])
    }

    @Test("Erro de página: rodapé com 'Tentar de novo'; retry repete a mesma página e segue")
    func erroDePaginaERetry() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        cenario.lista.falharUmaVez(pagina: 1, com: .semConexao)
        await vm.send(.apareceu)

        await vm.send(.chegouPerto(vm.state.posts[3].id))
        #expect(vm.state.paginacao == .erro(.semConexao, primeiraPagina: false))
        #expect(vm.state.posts.count == 4)
        // Perfil continua na tela: o erro é só da lista.
        #expect(vm.state.erro == nil)

        await vm.send(.tocouTentarDeNovoPagina)
        #expect(vm.state.paginacao == .ocioso)
        #expect(vm.state.posts.count == 8)
        #expect(cenario.lista.pedidos == [0, 1, 1])
    }

    // MARK: - Seguir

    @Test("Seguir otimista: muda na hora; servidor recusa → reverte e anuncia")
    func seguirOtimistaComReversao() async throws {
        let portao = Portao()
        let cenario = Cenario(seguindo: FakeSeguindoRepository(respostas: [.servidorIndisponivel], portao: portao))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(!vm.state.seguindo)

        let toque = Task { await vm.send(.tocouSeguir) }
        try await aguardar { vm.state.seguindo }
        // Antes do servidor responder: já está "seguindo" e ninguém anunciou nada (o toggle fala sozinho).
        try await portao.aguardarChegadas(1)
        #expect(vm.state.seguindo)
        #expect(cenario.announcer.mensagens.isEmpty)

        await portao.abrir()
        await toque.value

        #expect(!vm.state.seguindo)
        #expect(cenario.announcer.mensagens == ["Não foi possível seguir Ana Ribeiro. Tente de novo."])
        #expect(cenario.analytics.events.contains(.falhaAoSeguir(pessoaID: "cam-1001")))
        #expect(try await !cenario.seguindo.estaSeguindo(Cenario.ana.id))
    }

    @Test("Seguir confirmado: fica seguindo, sem anúncio")
    func seguirConfirmado() async throws {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouSeguir)
        #expect(vm.state.seguindo)
        #expect(cenario.announcer.mensagens.isEmpty)
        #expect(cenario.analytics.events.contains(.seguiu(pessoaID: "cam-1001")))
        #expect(try await cenario.seguindo.estaSeguindo(Cenario.ana.id))
    }

    @Test("Deixar de seguir recusado: volta a seguir e anuncia")
    func deixarDeSeguirRevertido() async {
        let cenario = Cenario(seguindo: FakeSeguindoRepository(seguindo: [ExemplosDeDominio.ana], respostas: [.servidorIndisponivel]))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.seguindo)
        await vm.send(.tocouSeguir)
        #expect(vm.state.seguindo)
        #expect(cenario.announcer.mensagens == ["Não foi possível deixar de seguir Ana Ribeiro. Tente de novo."])
    }

    @Test("Seguir acompanha o banco: mudança feita fora da tela aparece no botão (D-09)")
    func seguirObservaBanco() async throws {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(!vm.state.seguindo)

        await cenario.seguindo.definirSeguidos([ExemplosDeDominio.ana])   // ex.: reenvio da fila, outra tela
        try await aguardar { vm.state.seguindo }
        await cenario.seguindo.definirSeguidos([])
        try await aguardar { !vm.state.seguindo }
    }

    @Test("Toques rápidos: vale o mais recente; a emissão do banco não desfaz o otimista no meio (D-09)")
    func seguirToqueMaisRecenteVence() async throws {
        let portao = Portao()
        let cenario = Cenario(seguindo: FakeSeguindoRepository(portao: portao))
        let vm = cenario.viewModel
        await vm.send(.apareceu)

        let primeiro = Task { await vm.send(.tocouSeguir) }      // seguir
        try await aguardar { vm.state.seguindo }
        try await portao.aguardarChegadas(1)
        let segundo = Task { await vm.send(.tocouSeguir) }       // deixar de seguir
        try await aguardar { !vm.state.seguindo }
        // O banco já disse "seguindo" (gravação otimista do primeiro toque), mas a tela fica no toque mais recente.
        try await Task.sleep(for: .milliseconds(50))
        #expect(!vm.state.seguindo)

        await portao.abrir()
        await primeiro.value
        await segundo.value
        #expect(!vm.state.seguindo)
        #expect(try await !cenario.seguindo.estaSeguindo(Cenario.ana.id))
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Seguir antes do perfil carregar não faz nada")
    func seguirSemPessoa() async {
        let cenario = Cenario()
        await cenario.viewModel.send(.tocouSeguir)
        #expect(!cenario.viewModel.state.seguindo)
        #expect(await cenario.seguindo.envios.isEmpty)
    }

    // MARK: - Segmento e seções

    @Test("Modo dados (aba Você) ligado e flag perfil_em_numeros ligada: abre em Em números, sem trocou_segmento")
    func modoDadosAbreEmNumeros() async {
        let cenario = Cenario(modoDados: true)
        #expect(cenario.viewModel.state.segmento == .emNumeros)
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.segmento == .emNumeros)
        #expect(!cenario.analytics.events.contains { $0.name == "trocou_segmento" })
    }

    @Test("Abre em Resumo nos outros casos: modo dados desligado, ou ligado com a flag desligada", arguments: [
        (false, true), (false, false), (true, false),
    ])
    func modoDadosAbreEmResumo(modoDados: Bool, flag: Bool) {
        let cenario = Cenario(flags: [.perfilEmNumeros: flag], modoDados: modoDados)
        #expect(cenario.viewModel.state.segmento == .resumo)
    }

    @Test("Trocar o segmento no Perfil com o modo dados ligado vale só para a tela")
    func modoDadosTrocaSoNaTela() async {
        let cenario = Cenario(modoDados: true)
        await cenario.viewModel.send(.tocouSegmento(.resumo))
        #expect(cenario.viewModel.state.segmento == .resumo)
        // Outro Perfil aberto com a mesma preferência volta a abrir em Em números.
        #expect(Cenario(modoDados: true).viewModel.state.segmento == .emNumeros)
    }

    @Test("D-39: pessoa sem números carrega normal, o segmentado continua e nada é anunciado", arguments: [false, true])
    func semNumeros(modoDados: Bool) async {
        let pessoa = ExemplosDeDominio.pessoaSemNumeros()
        let cenario = Cenario(rede: .success(pessoa), modoDados: modoDados)
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.pessoa == pessoa)
        #expect(vm.state.erro == nil)
        #expect(vm.state.mostraEmNumeros)
        #expect(vm.state.segmento == (modoDados ? .emNumeros : .resumo))
        await vm.send(.tocouSegmento(modoDados ? .resumo : .emNumeros))
        #expect(vm.state.segmento == (modoDados ? .resumo : .emNumeros))
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Troca de segmento é idempotente: tocar no selecionado não muda nem registra nada")
    func segmentoIdempotente() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        let eventosAntes = cenario.analytics.events

        await vm.send(.tocouSegmento(.resumo))
        #expect(vm.state.segmento == .resumo)
        #expect(cenario.analytics.events == eventosAntes)

        await vm.send(.tocouSegmento(.emNumeros))
        await vm.send(.tocouSegmento(.emNumeros))
        #expect(vm.state.segmento == .emNumeros)
        #expect(cenario.analytics.events == eventosAntes + [.trocouSegmento(tela: .perfil, segmento: "numeros")])
        // Trocar o segmento não recarrega nada.
        #expect(cenario.lista.pedidos == [0])
        #expect(await cenario.pessoas.politicas == [.padrao])
    }

    @Test("Seção: só troca quando muda")
    func secaoIdempotente() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.tocouSecao(.posts))
        #expect(cenario.analytics.events.isEmpty)
        await vm.send(.tocouSecao(.sobre))
        #expect(vm.state.secao == .sobre)
        #expect(cenario.analytics.events == [.trocouSecao(tela: .perfil, secao: "sobre")])
    }

    @Test("Flags desligadas escondem Em números, Alertas e Ver explicação")
    func flags() {
        let cenario = Cenario(flags: [.perfilEmNumeros: false, .alertas: false, .explicacaoDoPost: false])
        #expect(!cenario.viewModel.state.mostraEmNumeros)
        #expect(!cenario.viewModel.state.mostraAlertas)
        #expect(!cenario.viewModel.state.mostraExplicacao)
    }

    // MARK: - Navegação

    @Test("Ver explicação empilha o Post; Voltar desempilha")
    func navegacao() async {
        let cenario = Cenario()
        cenario.router.push(.perfil(Cenario.ana.id))
        await cenario.viewModel.send(.tocouPost("post-3"))
        #expect(cenario.router.path == [.perfil(Cenario.ana.id), .post("post-3")])
        cenario.router.pop()
        await cenario.viewModel.send(.tocouVoltar)
        #expect(cenario.router.path.isEmpty)
    }

    @Test("Alertas e Compartilhar abrem sheet; o Perfil sabe qual gatilho recebe o foco de volta")
    func sheets() async {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.tocouAlertas)
        #expect(vm.sheetAberta == .alertas(Cenario.ana.id))
        #expect(PerfilView.gatilho(de: vm.sheetAberta, pessoa: Cenario.ana.id) == .alertas)

        cenario.router.dismissSheet()
        await vm.send(.tocouCompartilhar)
        #expect(vm.sheetAberta == .compartilharPerfil(Cenario.ana.id))
        #expect(PerfilView.gatilho(de: vm.sheetAberta, pessoa: Cenario.ana.id) == .compartilhar)
        #expect(PerfilView.gatilho(de: .alertas("outra"), pessoa: Cenario.ana.id) == nil)
    }

    @Test("Link de compartilhar é o mesmo do deep link")
    func linkCompartilhar() throws {
        let url = CompartilharPerfilView.link("cam-1001")
        #expect(url.absoluteString == "monitorcidadao://perfil/cam-1001")
        #expect(DeepLink(url: url) == DeepLink(tab: .inicio, stack: [.perfil("cam-1001")]))
    }
}
