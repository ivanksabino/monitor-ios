import Analytics
import DesignSystem
import Domain
@testable import FeatureFeed
import Routing
import Testing
import TestSupport

@MainActor
@Suite("Início — Quem você segue")
struct QuemVoceSegueViewModelTests {
    private static let caio = PessoaResumo(
        id: "sen-2001", nome: "Caio Martins", cargo: .senador, partido: "PLV", uf: "RN", iniciais: "CM"
    )

    private static func makeViewModel(
        seguindo: FakeSeguindoRepository = FakeSeguindoRepository(),
        importacao: FakeImportacaoDeSeguidos = FakeImportacaoDeSeguidos(),
        router: Router = Router(),
        analytics: Analytics = .disabled,
        announcer: SpyAnnouncer = SpyAnnouncer()
    ) -> QuemVoceSegueViewModel {
        QuemVoceSegueViewModel(seguindo: seguindo, importacao: importacao, router: router, analytics: analytics, announcer: announcer)
    }

    @Test("Mostra a lista do aparelho e acompanha mudanças (importação inicial, Seguir no Perfil)")
    func lista() async throws {
        let repositorio = FakeSeguindoRepository(seguindo: [ExemplosDeDominio.ana])
        let analytics = SpyAnalyticsSink()
        let vm = Self.makeViewModel(seguindo: repositorio, analytics: Analytics(sinks: [analytics]))
        #expect(vm.state.carregando)

        let observacao = Task { await vm.send(.apareceu) }
        defer { observacao.cancel() }

        try await aguardar { !vm.state.carregando }
        #expect(vm.state.pessoas == [ExemplosDeDominio.ana])
        #expect(analytics.events == [.telaVista(.inicio)])

        await repositorio.definirSeguidos([ExemplosDeDominio.ana, Self.caio])
        try await aguardar { vm.state.pessoas.count == 2 }
        #expect(vm.state.pessoas.map(\.id) == ["cam-1001", "sen-2001"])
    }

    @Test("Lista vazia com a importação concluída sai do carregando (estado vazio)")
    func vazia() async throws {
        let vm = Self.makeViewModel()
        let observacao = Task { await vm.send(.apareceu) }
        defer { observacao.cancel() }
        try await aguardar { !vm.state.carregando }
        #expect(vm.state.pessoas.isEmpty)
        #expect(vm.state.erro == nil)
    }

    @Test("Importação inicial em curso com a lista vazia: esqueleto, não 'você não segue ninguém'; depois a lista")
    func importando() async throws {
        let repositorio = FakeSeguindoRepository()
        let importacao = FakeImportacaoDeSeguidos(status: .importando)
        let vm = Self.makeViewModel(seguindo: repositorio, importacao: importacao)
        let observacao = Task { await vm.send(.apareceu) }
        defer { observacao.cancel() }

        // O banco já respondeu (vazio), mas a importação não terminou.
        try await Task.sleep(for: .milliseconds(50))
        #expect(vm.state.carregando)
        #expect(vm.state.erro == nil)

        await repositorio.definirSeguidos([ExemplosDeDominio.ana])
        await importacao.definir(.concluida)
        try await aguardar { !vm.state.carregando }
        #expect(vm.state.pessoas == [ExemplosDeDominio.ana])
    }

    @Test("Importação falha com a lista vazia: erro anunciado; Tentar de novo importa e mostra a lista")
    func falhaERetry() async throws {
        let repositorio = FakeSeguindoRepository()
        let importacao = FakeImportacaoDeSeguidos(status: .falhou(.semConexao))
        let announcer = SpyAnnouncer()
        let vm = Self.makeViewModel(seguindo: repositorio, importacao: importacao, announcer: announcer)
        let observacao = Task { await vm.send(.apareceu) }
        defer { observacao.cancel() }

        try await aguardar { vm.state.erro != nil }
        #expect(vm.state.erro == .semConexao)
        #expect(!vm.state.carregando)
        #expect(announcer.mensagens == [QuemVoceSegueViewModel.mensagem(.semConexao)])

        await repositorio.definirSeguidos([ExemplosDeDominio.ana])
        await vm.send(.tocouTentarDeNovo)
        #expect(await importacao.chamadas == 1)
        try await aguardar { vm.state.pessoas == [ExemplosDeDominio.ana] }
        #expect(vm.state.erro == nil)
        #expect(!vm.state.carregando)
    }

    @Test("Importação falha mas já há gente salva: mostra a lista, sem erro")
    func falhaComLista() async throws {
        let vm = Self.makeViewModel(
            seguindo: FakeSeguindoRepository(seguindo: [ExemplosDeDominio.ana]),
            importacao: FakeImportacaoDeSeguidos(status: .falhou(.servidorIndisponivel))
        )
        let observacao = Task { await vm.send(.apareceu) }
        defer { observacao.cancel() }
        try await aguardar { !vm.state.pessoas.isEmpty }
        #expect(vm.state.erro == nil)
        #expect(!vm.state.carregando)
    }

    @Test("Mensagens de erro do Início em pt-BR")
    func mensagens() {
        #expect(QuemVoceSegueViewModel.mensagem(.semConexao) == "Sem conexão com a internet. Não foi possível carregar quem você segue.")
        #expect(QuemVoceSegueViewModel.mensagem(.servidorIndisponivel) == "Não foi possível carregar quem você segue.")
    }

    @Test("Tocar numa pessoa empilha o Perfil dela na aba")
    func abrePerfil() async {
        let router = Router()
        let vm = Self.makeViewModel(router: router)
        await vm.send(.tocouPessoa("cam-1001"))
        #expect(router.path == [.perfil("cam-1001")])
    }

    @Test("Linha: um nome acessível com tudo, falado sem os pontos médios")
    func textosDaLinha() {
        #expect(LinhaPessoa.label(ExemplosDeDominio.ana) == "Ana Ribeiro, Deputada federal, PEX, Paraíba")
        #expect(LinhaPessoa.subtitulo(ExemplosDeDominio.ana) == "Deputada federal · PEX · Paraíba")
    }
}

/// Anunciador espião: guarda o que iria para o VoiceOver.
@MainActor
final class SpyAnnouncer: A11yAnnouncing {
    private(set) var mensagens: [String] = []
    func announce(_ message: String) { mensagens.append(message) }
}
