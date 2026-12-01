import Analytics
import DesignSystem
import Domain
@testable import FeatureAjustes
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

/// Monta o `VoceViewModel` com dublês.
@MainActor
struct CenarioVoce {
    let seguindo: FakeSeguindoRepository
    let importacao: FakeImportacaoDeSeguidos
    let ajustes: FakeAjustesDoAparelho
    let apagar: FakeApagarDados
    let router = Router()
    let navigation = AppNavigation(selectedTab: .voce)
    let analytics = SpyAnalyticsSink()
    let announcer = SpyAnnouncer()
    let viewModel: VoceViewModel

    init(
        seguidos: [PessoaResumo] = [ExemplosDeDominio.ana],
        status: StatusImportacao = .concluida,
        ajustes: FakeAjustesDoAparelho = FakeAjustesDoAparelho()
    ) {
        seguindo = FakeSeguindoRepository(seguindo: seguidos)
        importacao = FakeImportacaoDeSeguidos(status: status)
        self.ajustes = ajustes
        apagar = FakeApagarDados(ajustes: ajustes)
        viewModel = VoceViewModel(
            seguindo: seguindo,
            importacao: importacao,
            ajustes: ajustes,
            apagarDados: apagar,
            versao: "1.0",
            build: "42",
            router: router,
            navigation: navigation,
            analytics: Analytics(sinks: [analytics]),
            announcer: announcer
        )
    }

    /// Começa a observar (como a `.task` da tela); o teste cancela no fim.
    func aparecer() -> Task<Void, Never> {
        let vm = viewModel
        return Task { await vm.send(.apareceu) }
    }
}

@MainActor
@Suite("VoceViewModel")
struct VoceViewModelTests {
    private static func pessoa(_ numero: Int) -> PessoaResumo {
        PessoaResumo(id: Pessoa.ID("cam-\(1000 + numero)"), nome: "Pessoa \(numero)", cargo: .deputadoFederal, partido: "PEX", uf: "PB", iniciais: "PX")
    }

    // MARK: - Padrões

    @Test("Padrões do contrato: votos e gastos ligados, resumo desligado, modo dados desligado, tema automático")
    func padroes() {
        let vm = CenarioVoce().viewModel
        #expect(vm.state.notificacao(.votos))
        #expect(vm.state.notificacao(.gastos))
        #expect(!vm.state.notificacao(.resumo))
        #expect(!vm.state.modoDados)
        #expect(vm.state.tema == .auto)
        #expect(!vm.state.escolhendoTema)
        #expect(!vm.state.confirmandoApagar)
        #expect(vm.versao == "1.0" && vm.build == "42")
    }

    @Test("Lê as escolhas já salvas no aparelho")
    func lerSalvas() {
        let ajustes = FakeAjustesDoAparelho(notificacoes: [.votos: false, .resumo: true], modoDados: true, tema: .escuro)
        let vm = CenarioVoce(ajustes: ajustes).viewModel
        #expect(!vm.state.notificacao(.votos))
        #expect(vm.state.notificacao(.resumo))
        #expect(vm.state.modoDados)
        #expect(vm.state.tema == .escuro)
    }

    // MARK: - Pessoas que você segue

    @Test("Contagem de quem você segue; tela_vista(voce); acompanha mudanças")
    func contagem() async throws {
        let cenario = CenarioVoce(seguidos: [ExemplosDeDominio.ana, Self.pessoa(2), Self.pessoa(3)])
        let tarefa = cenario.aparecer()
        defer { tarefa.cancel() }
        try await aguardar { cenario.viewModel.state.seguindo == 3 }
        #expect(cenario.analytics.events == [.telaVista(.voce)])

        await cenario.seguindo.definirSeguidos([ExemplosDeDominio.ana])
        try await aguardar { cenario.viewModel.state.seguindo == 1 }
    }

    @Test("Sem dado a linha some: antes da leitura e com a lista vazia enquanto importa ou se a importação falhou")
    func semDado() async throws {
        #expect(CenarioVoce().viewModel.state.seguindo == nil)

        let importando = CenarioVoce(seguidos: [], status: .importando)
        let tarefa = importando.aparecer()
        defer { tarefa.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(importando.viewModel.state.seguindo == nil)

        let falhou = CenarioVoce(seguidos: [], status: .falhou(.semConexao))
        let tarefa2 = falhou.aparecer()
        defer { tarefa2.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(falhou.viewModel.state.seguindo == nil)
    }

    @Test("Lista vazia com a importação concluída mostra 0; com cache, a importação falhando não esconde a contagem")
    func zeroEComCache() async throws {
        let vazia = CenarioVoce(seguidos: [])
        let tarefa = vazia.aparecer()
        defer { tarefa.cancel() }
        try await aguardar { vazia.viewModel.state.seguindo == 0 }

        let comCache = CenarioVoce(seguidos: [ExemplosDeDominio.ana], status: .falhou(.semConexao))
        let tarefa2 = comCache.aparecer()
        defer { tarefa2.cancel() }
        try await aguardar { comCache.viewModel.state.seguindo == 1 }
    }

    @Test("Plural: 0 pessoas, 1 pessoa, 3 pessoas que você segue (nome e rótulo visível)")
    func plural() {
        #expect(VoceTextos.seguindo(0) == "0 pessoas que você segue")
        #expect(VoceTextos.seguindo(1) == "1 pessoa que você segue")
        #expect(VoceTextos.seguindo(3) == "3 pessoas que você segue")
        #expect(VoceTextos.seguindoRotulo(0) == "pessoas que você segue")
        #expect(VoceTextos.seguindoRotulo(1) == "pessoa que você segue")
        #expect(VoceTextos.seguindoRotulo(12) == "pessoas que você segue")
    }

    @Test("'Pessoas que você segue' seleciona a aba Início sem empilhar e registra voce_foi_inicio")
    func foiInicio() async {
        let cenario = CenarioVoce()
        await cenario.viewModel.send(.tocouSeguindo)
        #expect(cenario.navigation.selectedTab == .inicio)
        #expect(cenario.navigation.router(for: .inicio).path.isEmpty)
        #expect(cenario.router.path.isEmpty)
        #expect(cenario.analytics.events == [.voceFoiInicio])
    }

    // MARK: - Interruptores

    @Test("Alternar cada notificação salva a escolha e registra voce_notificacao(tipo, ligado); sem anúncio", arguments: TipoNotificacao.allCases)
    func notificacao(tipo: TipoNotificacao) async {
        let cenario = CenarioVoce()
        let novo = !tipo.padrao
        await cenario.viewModel.send(.alternouNotificacao(tipo, ligada: novo))
        #expect(cenario.viewModel.state.notificacao(tipo) == novo)
        #expect(cenario.ajustes.notificacao(tipo) == novo)
        #expect(cenario.analytics.events == [.voceNotificacao(tipo: tipo.rawValue, ligado: novo)])
        #expect(cenario.announcer.mensagens.isEmpty)
        // As outras não mudam.
        for outro in TipoNotificacao.allCases where outro != tipo {
            #expect(cenario.viewModel.state.notificacao(outro) == outro.padrao)
        }
    }

    @Test("Alternar para o mesmo valor não salva nem registra (idempotente)")
    func notificacaoIdempotente() async {
        let cenario = CenarioVoce()
        await cenario.viewModel.send(.alternouNotificacao(.votos, ligada: true))
        await cenario.viewModel.send(.alternouModoDados(false))
        #expect(cenario.analytics.events.isEmpty)
        #expect(cenario.ajustes.notificacoes.isEmpty)
    }

    @Test("Modo dados: salva e registra voce_modo_dados(ligado)")
    func modoDados() async {
        let cenario = CenarioVoce()
        await cenario.viewModel.send(.alternouModoDados(true))
        #expect(cenario.viewModel.state.modoDados)
        #expect(cenario.ajustes.modoDados)
        await cenario.viewModel.send(.alternouModoDados(false))
        #expect(!cenario.ajustes.modoDados)
        #expect(cenario.analytics.events == [.voceModoDados(ligado: true), .voceModoDados(ligado: false)])
    }

    // MARK: - Tema

    @Test("Tema: abre a sheet; escolher salva, aplica (ajustes), muda o valor do botão, fecha e registra voce_tema")
    func tema() async {
        let cenario = CenarioVoce()
        let vm = cenario.viewModel
        await vm.send(.tocouTema)
        #expect(vm.state.escolhendoTema)

        await vm.send(.escolheuTema(.escuro))
        #expect(!vm.state.escolhendoTema)
        #expect(vm.state.tema == .escuro)
        #expect(cenario.ajustes.tema == .escuro)
        #expect(VoceTextos.tema(vm.state.tema) == "Escuro")
        #expect(cenario.analytics.events == [.voceTema(tema: "escuro")])
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Escolher o tema atual só fecha; fechar sem escolher não muda nada")
    func temaSemMudar() async {
        let cenario = CenarioVoce(ajustes: FakeAjustesDoAparelho(tema: .claro))
        let vm = cenario.viewModel
        await vm.send(.tocouTema)
        await vm.send(.escolheuTema(.claro))
        #expect(!vm.state.escolhendoTema)
        await vm.send(.tocouTema)
        await vm.send(.fechouSeletorTema)
        #expect(!vm.state.escolhendoTema)
        #expect(vm.state.tema == .claro)
        #expect(cenario.analytics.events.isEmpty)
    }

    @Test("Rótulos do tema e das opções da sheet")
    func rotulosTema() {
        #expect(TemaDoApp.allCases.map(VoceTextos.tema) == ["Automático", "Claro", "Escuro"])
        #expect(TemaDoApp.allCases.map(EscolherTemaView.nome) == ["Automático, segue o aparelho", "Claro", "Escuro"])
    }

    // MARK: - Apagar dados

    @Test("Apagar: confirma, limpa (cache, imagens e preferências), volta ao padrão, mantém seguindo, anuncia e registra")
    func apagar() async throws {
        let ajustes = FakeAjustesDoAparelho(notificacoes: [.votos: false], modoDados: true, tema: .escuro)
        let cenario = CenarioVoce(seguidos: [ExemplosDeDominio.ana, Self.pessoa(2)], ajustes: ajustes)
        let vm = cenario.viewModel
        let tarefa = cenario.aparecer()
        defer { tarefa.cancel() }
        try await aguardar { vm.state.seguindo == 2 }

        await vm.send(.tocouApagar)
        #expect(vm.state.confirmandoApagar)
        await vm.send(.confirmouApagar)

        #expect(!vm.state.confirmandoApagar)
        #expect(cenario.apagar.chamadas == 1)
        #expect(vm.state.notificacao(.votos))
        #expect(!vm.state.modoDados)
        #expect(vm.state.tema == .auto)
        #expect(vm.state.seguindo == 2)
        #expect(await cenario.seguindo.seguidos.count == 2)
        #expect(cenario.announcer.mensagens == ["Dados deste aparelho apagados."])
        #expect(cenario.analytics.events.last == .voceApagouDados)
    }

    @Test("Cancelar o diálogo não apaga nada nem anuncia")
    func cancelarApagar() async {
        let cenario = CenarioVoce(ajustes: FakeAjustesDoAparelho(tema: .escuro))
        await cenario.viewModel.send(.tocouApagar)
        await cenario.viewModel.send(.cancelouApagar)
        #expect(!cenario.viewModel.state.confirmandoApagar)
        #expect(cenario.apagar.chamadas == 0)
        #expect(cenario.viewModel.state.tema == .escuro)
        #expect(cenario.announcer.mensagens.isEmpty)
        #expect(cenario.analytics.events.isEmpty)
    }

    // MARK: - Sobre e rodapé

    @Test("Sobre empilha a leitura na pilha da aba Você e registra voce_leitura(id)", arguments: VoceViewModel.leiturasSobre)
    func sobre(id: String) async {
        let cenario = CenarioVoce()
        await cenario.viewModel.send(.tocouLeitura(id))
        #expect(cenario.router.path == [.leitura(id: id)])
        #expect(cenario.navigation.selectedTab == .voce)
        #expect(cenario.analytics.events == [.voceLeitura(id: id)])
    }

    @Test("Textos do Sobre, dos interruptores e do rodapé")
    func textos() {
        #expect(VoceViewModel.leiturasSobre.map(VoceTextos.leitura) == ["Fontes e metodologia", "Como usamos IA nos posts"])
        #expect(VoceTextos.nome(.votos) == "Votos de quem eu sigo, assim que a votação termina")
        #expect(VoceTextos.nome(.gastos) == "Gastos acima de 10 mil reais, cota parlamentar e diárias")
        #expect(VoceTextos.nome(.resumo) == "Resumo da semana, sábado, às 9h")
        #expect(VoceTextos.titulo(.gastos) == "Gastos acima de R$ 10 mil")
        #expect(VoceTextos.versao("1.0", build: "42") == "Versão 1.0 (42)")
        #expect(VoceTextos.versaoFalada("1.0", build: "42") == "Versão 1.0, build 42")
    }
}
