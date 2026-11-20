import Analytics
import Data
import Domain
import FeatureFlags
import FeaturePerfil
import Foundation
@testable import MonitorCidadao
import Routing
import Testing

/// Conta chamadas; a primeira fica presa num `Task.sleep` longo, que responde a cancelamento como a rede real.
private actor PrimeiraChamadaPresa {
    private(set) var chamadas = 0

    func passar() async throws {
        chamadas += 1
        if chamadas == 1 { try await Task.sleep(for: .seconds(30)) }
    }
}

/// `PessoaRepository` das fixtures, com a primeira revalidação presa.
private struct PessoaRepositoryPresa: PessoaRepository {
    let real: any PessoaRepository
    let porta: PrimeiraChamadaPresa

    func pessoaSalva(_ id: Pessoa.ID) async -> Pessoa? { await real.pessoaSalva(id) }

    func revalidarPessoa(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> Pessoa {
        try await porta.passar()
        return try await real.revalidarPessoa(id, politica: politica)
    }

    func observarPessoa(_ id: Pessoa.ID) -> AsyncStream<Pessoa?> { real.observarPessoa(id) }
}

/// PerfilViewModel com o `Paginator` real (Data) e os repositórios das fixtures: o que a feature sozinha
/// não testa (cancelamento chegando no Paginator, `iniciado` voltando, nova aparição).
@MainActor
@Suite("Perfil + Paginator real")
struct PerfilIntegracaoTests {
    @Test("Tela sai antes da resposta: ao voltar, pessoa e primeira página chegam")
    func cancelarEVoltar() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        let portaPessoa = PrimeiraChamadaPresa()
        let portaPosts = PrimeiraChamadaPresa()
        let real = PageSource<Post>.posts(de: "cam-1001", repository: container.postsRepository)
        let fonte = PageSource<Post>(cached: real.cached) { cursor, politica in
            try await portaPosts.passar()
            return try await real.fetch(cursor, politica)
        }
        let vm = PerfilViewModel(
            pessoaID: "cam-1001",
            obterPerfil: ObterPerfil(repository: PessoaRepositoryPresa(real: container.pessoaRepository, porta: portaPessoa)),
            seguir: container.seguirPessoa,
            seguindoRepository: container.seguindoRepository,
            posts: CursorPaginator(source: fonte),
            router: Router(),
            analytics: .disabled,
            featureFlags: LocalFeatureFlags(),
            announcer: container.announcer
        )

        let primeira = Task { await vm.send(.apareceu) }
        try await esperar {
            let pessoa = await portaPessoa.chamadas
            let posts = await portaPosts.chamadas
            return pessoa == 1 && posts == 1
        }
        primeira.cancel()   // troca de aba: o SwiftUI cancela a `.task`
        await primeira.value
        #expect(vm.state.pessoa == nil)
        #expect(vm.state.posts.isEmpty)
        #expect(vm.state.paginacao == .ocioso)

        await vm.send(.apareceu)
        #expect(vm.state.pessoa?.nome == "Ana Ribeiro")
        #expect(!vm.state.carregando)
        #expect(vm.state.erro == nil)
        #expect(vm.state.posts.count == 4)
        #expect(await portaPessoa.chamadas == 2)
        #expect(await portaPosts.chamadas == 2)
    }

    private func esperar(timeout: Duration = .seconds(5), _ condicao: () async -> Bool) async throws {
        let limite = ContinuousClock.now + timeout
        while await !condicao() {
            guard ContinuousClock.now < limite else {
                Issue.record("condição não ficou verdadeira a tempo")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
