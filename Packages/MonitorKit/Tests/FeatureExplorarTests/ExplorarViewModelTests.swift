import Analytics
import DesignSystem
import Domain
@testable import FeatureExplorar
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

/// Debounce controlado: cada espera fica presa até o teste liberar (ou é cancelada com a busca).
final class DebounceControlado: Sendable {
    let portao = Portao()

    var esperar: @Sendable (Duration) async throws -> Void {
        { [portao] _ in
            await portao.esperar()
            try Task.checkCancellation()
        }
    }
}

/// Monta o `ExplorarViewModel` com dublês.
@MainActor
struct CenarioExplorar {
    let bancadas: FakeBancadaRepository
    let buscas: FakeBuscaRepository
    let preferencia: FakePreferenciaDeUF
    let router = Router()
    let navigation = AppNavigation(selectedTab: .explorar)
    let analytics = SpyAnalyticsSink()
    let announcer = SpyAnnouncer()
    let debounce = DebounceControlado()
    let viewModel: ExplorarViewModel

    init(
        uf: String? = nil,
        salvas: [Bancada] = [],
        rede: [String: Result<Bancada, AppError>] = [:],
        busca: [String: Result<[PessoaComPresenca], AppError>] = [:]
    ) {
        bancadas = FakeBancadaRepository(salvas: salvas, rede: rede)
        buscas = FakeBuscaRepository(respostas: busca)
        preferencia = FakePreferenciaDeUF(uf: uf)
        viewModel = ExplorarViewModel(
            bancadas: bancadas,
            buscas: buscas,
            preferencia: preferencia,
            router: router,
            navigation: navigation,
            analytics: Analytics(sinks: [analytics]),
            announcer: announcer,
            esperar: debounce.esperar
        )
    }

    /// Espera a busca agendada terminar.
    func terminarBusca() async {
        await viewModel.tarefaBusca?.value
    }
}

@MainActor
@Suite("ExplorarViewModel")
struct ExplorarViewModelTests {
    static let ana = ExemplosDeDominio.pessoaComPresenca("cam-1001", nome: "Ana Ribeiro")

    // MARK: - Bancada

    @Test("Primeira abertura: PB, Câmara, carregando → card com 3 pessoas e o total; tela_vista(explorar)")
    func carregarBancada() async {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        #expect(vm.state.uf == "PB")
        #expect(vm.state.casa == .camara)
        #expect(vm.state.statusBancada == .carregando)

        await vm.send(.apareceu)
        #expect(vm.state.statusBancada == .conteudo)
        #expect(vm.state.bancada?.total == 12)
        #expect(vm.pessoasDoCard.count == 3)
        #expect(!vm.state.doCache)
        #expect(!vm.state.mostrandoDadosSalvos)
        #expect(cenario.analytics.events == [.telaVista(.explorar)])
        #expect(cenario.announcer.mensagens.isEmpty)
        let chamadas = await cenario.bancadas.chamadas
        #expect(chamadas.count == 1)
        #expect(chamadas.first?.uf == "PB" && chamadas.first?.cursor == nil && chamadas.first?.politica == .padrao)
    }

    @Test("Aparecer de novo não recarrega (mas registra a tela)")
    func apareceuIdempotente() async {
        let cenario = CenarioExplorar()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.apareceu)
        #expect(await cenario.bancadas.chamadas.count == 1)
        #expect(cenario.analytics.events == [.telaVista(.explorar), .telaVista(.explorar)])
    }

    @Test("UF salva no aparelho é a da abertura; sigla inválida salva cai em PB")
    func ufSalva() {
        #expect(CenarioExplorar(uf: "PE").viewModel.state.uf == "PE")
        #expect(CenarioExplorar(uf: "zz").viewModel.state.uf == "PB")
    }

    @Test("Cache + revalidando: mostra o salvo sem anúncio e sem aviso; a rede substitui")
    func cacheRevalidando() async throws {
        let salva = ExemplosDeDominio.bancada(total: 12, quantos: 2)
        let cenario = CenarioExplorar(salvas: [salva])
        let portao = Portao()
        await cenario.bancadas.segurarProximas(em: portao)
        let vm = cenario.viewModel

        let carga = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        #expect(vm.state.statusBancada == .conteudo)
        #expect(vm.state.bancada == salva)
        #expect(vm.state.doCache)
        #expect(!vm.state.mostrandoDadosSalvos)

        await portao.abrir()
        await carga.value
        #expect(vm.state.bancada == ExemplosDeDominio.bancada())
        #expect(!vm.state.doCache)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Offline com cache: o salvo fica e o aviso 'Mostrando dados salvos' acende, sem erro nem anúncio")
    func offlineComCache() async {
        let salva = ExemplosDeDominio.bancada()
        let cenario = CenarioExplorar(salvas: [salva], rede: ["PB/camara": .failure(.semConexao)])
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.statusBancada == .conteudo)
        #expect(cenario.viewModel.state.bancada == salva)
        #expect(cenario.viewModel.state.mostrandoDadosSalvos)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Erro sem cache: estado de erro anunciado; Tentar de novo carrega")
    func erroSemCacheETentarDeNovo() async {
        let cenario = CenarioExplorar(rede: ["PB/camara": .failure(.servidorIndisponivel)])
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.statusBancada == .erro(.servidorIndisponivel))
        #expect(cenario.announcer.mensagens == ["Não foi possível carregar a bancada."])

        await cenario.bancadas.responder("PB", .camara, .success(ExemplosDeDominio.bancada()))
        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.statusBancada == .conteudo)
        #expect(vm.state.bancada?.total == 12)
    }

    @Test("Puxar para atualizar ignora o cache HTTP")
    func puxarParaAtualizar() async {
        let cenario = CenarioExplorar()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.puxouParaAtualizar)
        #expect(await cenario.bancadas.chamadas.map(\.politica) == [.padrao, .ignorarCache])
    }

    // MARK: - Casa

    @Test("Trocar casa carrega o Senado e registra explorar_casa; tocar de novo não faz nada (idempotente)")
    func trocarCasa() async {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        await vm.send(.apareceu)

        await vm.send(.tocouCasa(.senado))
        #expect(vm.state.casa == .senado)
        #expect(vm.state.bancada?.casa == .senado)
        #expect(cenario.analytics.events.last == .explorarCasa(casa: "senado"))

        let antes = cenario.analytics.events.count
        await vm.send(.tocouCasa(.senado))
        #expect(await cenario.bancadas.chamadas.count == 2)
        #expect(cenario.analytics.events.count == antes)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Resposta velha de outra casa é descartada")
    func respostaVelhaDescartada() async throws {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        let portao = Portao()
        await cenario.bancadas.segurarProximas(em: portao)
        let camara = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        let senado = Task { await vm.send(.tocouCasa(.senado)) }
        try await portao.aguardarChegadas(2)
        await portao.abrir()
        await camara.value
        await senado.value
        #expect(vm.state.casa == .senado)
        #expect(vm.state.bancada?.casa == .senado)
    }

    // MARK: - UF

    @Test("Trocar UF: salva, fecha a sheet, recarrega, registra explorar_mudou_uf e anuncia uma vez")
    func trocarUF() async {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouMudarUF)
        #expect(vm.state.escolhendoUF)

        await vm.send(.escolheuUF("PE"))
        #expect(!vm.state.escolhendoUF)
        #expect(vm.state.uf == "PE")
        #expect(cenario.preferencia.salva == "PE")
        #expect(vm.state.bancada?.uf == "PE")
        #expect(cenario.analytics.events.contains(.explorarMudouUF(uf: "PE")))
        #expect(cenario.announcer.mensagens == ["Mostrando a bancada de Pernambuco"])
        #expect(await cenario.bancadas.chamadas.map(\.uf) == ["PB", "PE"])
    }

    @Test("Escolher a mesma UF só fecha (sem recarregar nem anunciar); fechar sem escolher também")
    func mesmaUF() async {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouMudarUF)
        await vm.send(.escolheuUF("PB"))
        #expect(!vm.state.escolhendoUF)
        await vm.send(.tocouMudarUF)
        await vm.send(.fechouSeletorUF)
        #expect(!vm.state.escolhendoUF)
        #expect(await cenario.bancadas.chamadas.count == 1)
        #expect(cenario.preferencia.salva == nil)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("UF apagada fora daqui (Você → Apagar dados): ao aparecer volta ao padrão PB e recarrega, sem anunciar")
    func ufApagadaNaAbaVoce() async {
        let cenario = CenarioExplorar(uf: "PE")
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.uf == "PE")
        cenario.preferencia.apagar()

        await vm.send(.apareceu)
        #expect(vm.state.uf == "PB")
        #expect(vm.state.bancada?.uf == "PB")
        #expect(await cenario.bancadas.chamadas.map(\.uf) == ["PE", "PB"])
        #expect(cenario.announcer.mensagens.isEmpty)
        #expect(!cenario.analytics.events.contains { $0.name == "explorar_mudou_uf" })

        // Sem mudança, aparecer de novo não recarrega.
        await vm.send(.apareceu)
        #expect(await cenario.bancadas.chamadas.count == 2)
    }

    @Test("UF que falha sem cache: anuncia o erro em vez de 'Mostrando a bancada'")
    func trocarUFComErro() async {
        let cenario = CenarioExplorar(rede: ["SP/camara": .failure(.semConexao)])
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.escolheuUF("SP"))
        #expect(cenario.viewModel.state.statusBancada == .erro(.semConexao))
        #expect(cenario.announcer.mensagens == ["Não foi possível carregar a bancada."])
    }

    @Test("UF sem bancada: card vazio (total 0)")
    func ufSemBancada() async {
        let vazia = Bancada(uf: "SP", casa: .camara, total: 0, itens: [], proximoCursor: nil, atualizadoEm: nil)
        let cenario = CenarioExplorar(uf: "SP", rede: ["SP/camara": .success(vazia)])
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.statusBancada == .conteudo)
        #expect(cenario.viewModel.pessoasDoCard.isEmpty)
    }

    // MARK: - Busca

    @Test("Debounce: digitar 'a', 'an', 'ana' rápido faz uma busca só, com o último termo")
    func debounce() async throws {
        let cenario = CenarioExplorar(busca: ["ana": .success([Self.ana])])
        let vm = cenario.viewModel
        await vm.send(.digitou("a"))
        #expect(vm.state.busca == .inativa)
        await vm.send(.digitou("an"))
        #expect(vm.state.busca == .buscando)
        await vm.send(.digitou("ana"))
        #expect(vm.state.busca == .buscando)
        try await cenario.debounce.portao.aguardarChegadas(2)
        await cenario.debounce.portao.abrir()
        await cenario.terminarBusca()

        #expect(await cenario.buscas.termos == ["ana"])
        #expect(vm.state.busca == .resultados([Self.ana]))
        #expect(cenario.announcer.mensagens == ["1 resultado"])
        #expect(cenario.analytics.events == [.explorarBusca(tamanhoTermo: 3, resultados: 1)])
    }

    @Test("Mínimo de 2 caracteres (sem os espaços das pontas): não busca e mostra o conteúdo normal")
    func minimo() async {
        let cenario = CenarioExplorar()
        let vm = cenario.viewModel
        await vm.send(.digitou(" a "))
        #expect(vm.state.busca == .inativa)
        #expect(!vm.state.buscaAtiva)
        #expect(vm.tarefaBusca == nil)
        await cenario.debounce.portao.abrir()
        #expect(await cenario.buscas.termos.isEmpty)
    }

    @Test("Vários resultados: anúncio único '3 resultados'")
    func variosResultados() async {
        let tres = (1...3).map { ExemplosDeDominio.pessoaComPresenca("p\($0)", nome: "Pessoa \($0)") }
        let cenario = CenarioExplorar(busca: ["pex": .success(tres)])
        await cenario.debounce.portao.abrir()
        await cenario.viewModel.send(.digitou("pex"))
        await cenario.terminarBusca()
        #expect(cenario.announcer.mensagens == ["3 resultados"])
    }

    @Test("Sem resultado: lista vazia e anúncio 'Nenhum resultado'; analytics sem o termo")
    func semResultado() async {
        let cenario = CenarioExplorar()
        await cenario.debounce.portao.abrir()
        await cenario.viewModel.send(.digitou("fulano"))
        await cenario.terminarBusca()
        #expect(cenario.viewModel.state.busca == .resultados([]))
        #expect(cenario.announcer.mensagens == ["Nenhum resultado"])
        #expect(cenario.analytics.events == [.explorarBusca(tamanhoTermo: 6, resultados: 0)])
        // O termo nunca vai para analytics.
        #expect(!cenario.analytics.events.flatMap { $0.parameters.values }.contains { $0.contains("fulano") })
    }

    @Test("Erro da busca: estado de erro anunciado; Tentar de novo busca já, sem debounce")
    func erroDaBusca() async {
        let cenario = CenarioExplorar(busca: ["ana": .failure(.semConexao)])
        let vm = cenario.viewModel
        await cenario.debounce.portao.abrir()
        await vm.send(.digitou("ana"))
        await cenario.terminarBusca()
        #expect(vm.state.busca == .erro(.semConexao))
        #expect(cenario.announcer.mensagens == ["Não foi possível buscar."])

        await cenario.buscas.responder("ana", .success([Self.ana]))
        await vm.send(.tocouTentarDeNovoBusca)
        await cenario.terminarBusca()
        #expect(vm.state.busca == .resultados([Self.ana]))
        #expect(cenario.announcer.mensagens == ["Não foi possível buscar.", "1 resultado"])
        #expect(await cenario.buscas.termos == ["ana", "ana"])
    }

    @Test("Limpar busca volta ao conteúdo normal e descarta a resposta pendente (sem anúncio)")
    func limpar() async throws {
        let cenario = CenarioExplorar(busca: ["ana": .success([Self.ana])])
        let vm = cenario.viewModel
        await vm.send(.digitou("ana"))
        let pendente = try #require(vm.tarefaBusca)
        await vm.send(.limpouBusca)
        #expect(vm.state.termo.isEmpty)
        #expect(vm.state.busca == .inativa)
        await cenario.debounce.portao.abrir()
        await pendente.value
        #expect(vm.state.busca == .inativa)
        #expect(await cenario.buscas.termos.isEmpty)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("O mesmo texto de novo não reagenda a busca")
    func mesmoTexto() async {
        let cenario = CenarioExplorar(busca: ["ana": .success([Self.ana])])
        await cenario.debounce.portao.abrir()
        await cenario.viewModel.send(.digitou("ana"))
        await cenario.terminarBusca()
        await cenario.viewModel.send(.digitou("ana"))
        await cenario.terminarBusca()
        #expect(await cenario.buscas.termos == ["ana"])
        #expect(cenario.announcer.mensagens == ["1 resultado"])
    }

    // MARK: - Navegação

    @Test("Pessoa abre o Perfil na pilha da aba e registra a origem")
    func abrirPerfil() async {
        let cenario = CenarioExplorar()
        await cenario.viewModel.send(.tocouPessoa("cam-1001", origem: .bancada))
        await cenario.viewModel.send(.tocouPessoa("cam-1003", origem: .busca))
        #expect(cenario.router.path == [.perfil("cam-1001"), .perfil("cam-1003")])
        #expect(cenario.analytics.events == [.explorarAbriuPerfil(origem: .bancada), .explorarAbriuPerfil(origem: .busca)])
    }

    @Test("Ver todos empilha a Bancada da UF e casa atuais")
    func verTodos() async {
        let cenario = CenarioExplorar(uf: "PE")
        await cenario.viewModel.send(.tocouCasa(.senado))
        await cenario.viewModel.send(.tocouVerTodos)
        #expect(cenario.router.path == [.bancada(uf: "PE", casa: .senado)])
    }

    @Test("Card do Entenda troca para a aba Entenda, sem empilhar")
    func entenda() async {
        let cenario = CenarioExplorar()
        await cenario.viewModel.send(.tocouEntenda)
        #expect(cenario.navigation.selectedTab == .entenda)
        #expect(cenario.router.path.isEmpty)
    }

    @Test("Tema e lista abrem 'Em breve' com o título")
    func emBreve() async throws {
        let cenario = CenarioExplorar()
        let saude = try #require(TemaExplorar.todos.first)
        let lista = try #require(ListaExplorar.todas(uf: "PB").first)
        await cenario.viewModel.send(.tocouTema(saude))
        await cenario.viewModel.send(.tocouLista(lista))
        #expect(cenario.router.path == [.emBreve(titulo: "Saúde"), .emBreve(titulo: "Quem mais faltou")])
    }
}

@Suite("Textos do Explorar")
struct ExplorarTextosTests {
    static let ana = ExemplosDeDominio.pessoaComPresenca("cam-1001", nome: "Ana Ribeiro")

    @Test("Linha da bancada e da busca: visível com ponto médio, falado sem")
    func linhaDePessoa() {
        #expect(ExplorarTextos.subtitulo(Self.ana.pessoa, comUF: false) == "Deputada federal · PEX")
        #expect(ExplorarTextos.subtitulo(Self.ana.pessoa, comUF: true) == "Deputada federal · PEX · Paraíba")
        let ana92 = ExemplosDeDominio.pessoaComPresenca("cam-1001", nome: "Ana Ribeiro", presenca: 92)
        #expect(ExplorarTextos.label(ana92, comUF: false) == "Ana Ribeiro, Deputada federal, PEX, 92% de presença")
        #expect(ExplorarTextos.label(ana92, comUF: true) == "Ana Ribeiro, Deputada federal, PEX, Paraíba, 92% de presença")
        let semPresenca = ExemplosDeDominio.pessoaComPresenca("x", nome: "Rui Lima", cargo: .senador, partido: "PNM", presenca: nil)
        #expect(ExplorarTextos.label(semPresenca, comUF: false) == "Rui Lima, Senador, PNM")
        #expect(ExplorarTextos.presencaValor(92) == "92%")
    }

    @Test("Card e tela da bancada")
    func bancada() {
        #expect(ExplorarTextos.grupoLabel(.camara, total: 12, uf: "PB") == "Deputados federais, 12 da Paraíba")
        #expect(ExplorarTextos.grupoLabel(.senado, total: 3, uf: "PE") == "Senadores, 3 de Pernambuco")
        #expect(ExplorarTextos.verTodos(.camara, total: 12, uf: "PB") == "Ver os 12 deputados da Paraíba")
        #expect(ExplorarTextos.verTodos(.senado, total: 3, uf: "PB") == "Ver os 3 senadores da Paraíba")
        #expect(ExplorarTextos.tituloBancada(.camara, uf: "PB") == "Deputados federais da Paraíba")
        #expect(ExplorarTextos.tituloBancada(.senado, uf: "CE") == "Senadores do Ceará")
        #expect(ExplorarTextos.fimBancada(.camara, quantidade: 12, uf: "PB") == "Você viu os 12 deputados da Paraíba")
        #expect(ExplorarTextos.fimBancada(.senado, quantidade: 3, uf: "PE") == "Você viu os 3 senadores de Pernambuco")
        #expect(ExplorarTextos.linhaUF("PB") == "Seu estado: Paraíba")
        #expect(ExplorarTextos.anuncioUF("PE") == "Mostrando a bancada de Pernambuco")
    }

    @Test("Busca, temas e listas")
    func buscaTemasListas() throws {
        #expect(ExplorarTextos.anuncioResultados(0) == "Nenhum resultado")
        #expect(ExplorarTextos.anuncioResultados(1) == "1 resultado")
        #expect(ExplorarTextos.anuncioResultados(15) == "15 resultados")
        #expect(ExplorarTextos.semResultado("fulano") == "Ninguém encontrado para “fulano”. A busca é por nome, partido ou estado.")
        #expect(TemaExplorar.todos.map(\.slug) == ["saude", "educacao", "transporte", "seguranca", "meio_ambiente", "impostos"])
        #expect(TemaExplorar.todos.first?.label == "Saúde, em breve")
        let lista = try #require(ListaExplorar.todas(uf: "PB").first)
        #expect(lista.label == "Quem mais faltou. Deputados da Paraíba, Câmara, em breve")
        #expect(lista.fonte == "Deputados da Paraíba · Câmara · em breve")
    }

    @Test("Temas e listas: textos exatos do contrato (D-43)")
    func textosEmBreve() {
        #expect(TemaExplorar.todos.map(\.nome) == ["Saúde", "Educação", "Transporte", "Segurança", "Meio ambiente", "Impostos"])
        #expect(TemaExplorar.todos.allSatisfy { $0.info == "Em breve" && $0.label == "\($0.nome), em breve" })
        let listas = ListaExplorar.todas(uf: "PB")
        #expect(listas.map(\.titulo) == [
            "Quem mais faltou",
            "Maiores gastos da cota",
            "Projetos que andaram na semana",
            "Para onde foram as emendas da bancada",
        ])
        #expect(listas.map(\.fonte) == [
            "Deputados da Paraíba · Câmara · em breve",
            "Deputados da Paraíba · Câmara · em breve",
            "Câmara e Senado · em breve",
            "Por área, bancada da Paraíba · Portal da Transparência · em breve",
        ])
        #expect(listas.map(\.label) == [
            "Quem mais faltou. Deputados da Paraíba, Câmara, em breve",
            "Maiores gastos da cota. Deputados da Paraíba, Câmara, em breve",
            "Projetos que andaram na semana. Câmara e Senado, em breve",
            "Para onde foram as emendas da bancada. Por área, bancada da Paraíba, Portal da Transparência, em breve",
        ])
    }

    @Test("Nenhum tema ou lista mostra ou fala número nem 'atualizado' (D-43)", arguments: UnidadeFederativa.siglas)
    func semNumeroFicticio(uf: String) {
        let temas = TemaExplorar.todos.flatMap { [$0.nome, $0.info, $0.label] }
        let listas = ListaExplorar.todas(uf: uf).flatMap { [$0.titulo, $0.fonte, $0.label] }
        for texto in temas + listas {
            let temDigito = texto.contains { $0.isNumber }
            #expect(!temDigito, "com dígito: \(texto)")
            #expect(!texto.localizedCaseInsensitiveContains("atualizad"), "com atualização: \(texto)")
        }
    }

    @Test("Todas as 27 UFs têm nome e preposição no catálogo")
    func ufs() {
        for uf in UnidadeFederativa.siglas {
            #expect(FormatoParlamentar.uf(uf) != uf, "sem nome: \(uf)")
            #expect(!FormatoParlamentar.ufComPreposicao(uf).hasPrefix("de \(uf)"), "sem preposição: \(uf)")
        }
    }
}
