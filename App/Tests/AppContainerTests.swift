import APIClient
import Foundation
@testable import MonitorCidadao
import Data
import Database
import Domain
import FeatureFlags
import Network
import Routing
import Testing

@MainActor
@Suite("Raiz de composição")
struct AppContainerTests {
    private struct SeguindoDTO: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String; let nome: String }
        let itens: [Item]
    }

    @Test("O app usa a segurança de transporte padrão: sem pinning, sem mTLS")
    func segurancaDesligada() {
        #expect(AppContainer.transportSecurity == .default)
        #expect(!AppContainer.transportSecurity.isEnabled)
    }

    @Test("Em Debug, as fixtures estão no bundle e respondem pela pilha de rede real")
    func fixturesNoBundleDebug() async throws {
        let store = try #require(FixtureStore.bundled(in: .main))
        #expect(store.data(named: "seguindo.json") != nil)
        #expect(store.data(named: "pessoa_cam-1001.json") != nil)

        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        let seguindo = try await container.httpClient.send(Endpoint<SeguindoDTO>(path: "/v1/seguindo"))
        #expect(seguindo.itens.first?.nome == "Ana Ribeiro")
    }

    @Test("Modo falha das fixtures por argumento de launch")
    func modoFalha() async throws {
        // Configuração por sessão: este container falha, o do app hospedeiro (e os outros testes) não.
        let container = AppContainer(launchArguments: ["-fixtures_falha", "YES", "-fixtures_latencia_ms", "0"], database: try .inMemory())

        do {
            _ = try await container.httpClient.send(Endpoint<EmptyResponse>(path: "/v1/seguindo/cam-1001", method: .post))
            Issue.record("deveria falhar")
        } catch {
            guard case .http(let falha) = error else { Issue.record("veio \(error)"); return }
            #expect(falha.status == 503)
        }
    }

    @Test("Modo falha de um container não contamina outro criado em paralelo")
    func fixturesPorContainer() async throws {
        let falhando = AppContainer(launchArguments: ["-fixtures_falha", "YES", "-fixtures_latencia_ms", "0"], database: try .inMemory())
        let normal = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        #expect(falhando.fixtures?.configuration?.failAll == true)
        #expect(normal.fixtures?.configuration?.failAll == false)

        let seguindo = try await normal.httpClient.send(Endpoint<SeguindoDTO>(path: "/v1/seguindo"))
        #expect(!seguindo.itens.isEmpty)
    }

    @Test("Em Debug, -ff_<flag> sobrescreve a flag")
    func flagPorArgumento() throws {
        let container = AppContainer(launchArguments: ["-ff_alertas", "NO"], database: try .inMemory())
        #expect(!container.featureFlags.isEnabled(.alertas))
        #expect(container.featureFlags.isEnabled(.perfilEmNumeros))
    }

    @Test("Um Router por aba, independentes")
    func routersPorAba() throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        #expect(Set(container.routers.keys) == Set(Routing.Tab.allCases))
        try #require(container.routers[.inicio]).push(.perfil("cam-1001"))
        #expect(container.routers[.explorar]?.path.isEmpty == true)
    }

    @Test("Repositórios e use cases ligados às fixtures pela pilha real: perfil, posts e seguidos")
    func dadosPontaAPonta() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())

        var eventos: [PerfilCarregado] = []
        for await evento in container.obterPerfil("cam-1001") { eventos.append(evento) }
        #expect(eventos.last?.origem == .rede)
        #expect(eventos.last?.pessoa?.nome == "Ana Ribeiro")

        let paginator = container.makePaginatorPosts("cam-1001")
        await paginator.loadFirst()
        #expect(paginator.state.itens.count == 4)

        await container.sincronizarAoAbrir()
        #expect(try await container.seguindoRepository.estaSeguindo("sen-2001"))
    }

    @Test("Seguir com o modo falha das fixtures (503) reverte")
    func seguirComFalha() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_falha", "YES", "-fixtures_latencia_ms", "0"], database: try .inMemory())
        let ana = PessoaResumo(id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR")
        #expect(await container.seguirPessoa(ana, seguir: true) == .revertido(seguindo: false, erro: .servidorIndisponivel))
    }

    @Test("Argumentos de launch")
    func argumentos() {
        let args = LaunchArguments(["App", "-a", "YES", "-b", "0", "-c", "12.5", "-d"])
        #expect(args.bool("-a") == true)
        #expect(args.bool("-b") == false)
        #expect(args.double("-c") == 12.5)
        #expect(args.value("-d") == nil)
        #expect(args.bool("-x") == nil)
    }
}
