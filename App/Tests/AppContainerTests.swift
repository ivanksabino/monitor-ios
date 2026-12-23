import APIClient
import Foundation
@testable import MonitorCidadao
import Data
import Database
import Domain
import FeatureFlags
import Network
import Routing
import Storage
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

    @Test("Cache das emendas no formato antigo (D-47): o app abre, a rede repõe, e seguidos, fila e preferências ficam")
    func cacheAntigoDasEmendas() async throws {
        let pasta = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        let suite = "cache-antigo-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // O que a versão anterior deixou no aparelho (texto fixo: não gerar com os DTOs de hoje).
        do {
            let antigo = try AppDatabase.onDisk(in: pasta)
            try await antigo.salvarPessoa(PessoaRecord(id: "cam-1001", nome: "Ana Ribeiro", dados: #"""
            {"id":"cam-1001","nome":"Ana Ribeiro","cargo":"deputada_federal","partido":"PEX","uf":"PB","iniciais":"AR",
            "em_exercicio":true,"mandato":{"inicio":2027,"fim":2031,"numero":1},
            "resumo":{"ano":2027,"cota_centavos":11234018,"emendas_indicadas_centavos":840000000},
            "numeros":{"emendas_pagas_centavos":310000000,"emendas_indicadas_centavos":840000000},
            "atualizado_em":"2027-03-12T21:40:00Z"}
            """#, atualizadoEm: .now, salvoEm: .now))
            try await antigo.salvarDinheiro(DinheiroRecord(pessoaId: "cam-1001", ano: 2027, json: #"""
            {"pessoa_id":"cam-1001","ano":2027,"casa":"camara","fontes":[],"atualizado_em":"2027-11-19T09:00:00Z",
            "emendas":{"indicadas_centavos":840000000,"pagas_centavos":310000000,"pago_pct":37,
            "por_municipio":[{"ibge":"2507507","municipio":"João Pessoa","area":"saúde","pagas_centavos":120000000}],
            "outros":{"municipios":11,"pagas_centavos":40000000}}}
            """#, atualizadoEm: .now))
            try await antigo.salvarSeguido(SeguidoRecord(
                pessoaId: "cam-1002", nome: "Carlos Menezes", cargo: "deputado_federal", partido: "PEX", uf: "PB", iniciais: "CM", seguidoEm: .now
            ))
            try await antigo.enfileirar(FilaEnvioRecord(tipo: "teste", alvoId: "cam-1002", payload: "{}", tentativas: 0, criadoEm: .now))
            try await antigo.salvarMetadado("marca", valor: "1")
            try antigo.writer.close()
        }
        AjustesNasPreferencias(preferences: UserDefaultsPreferences(defaults: defaults)).tema = .escuro
        UFNasPreferencias(preferences: UserDefaultsPreferences(defaults: defaults)).salvar("PE")

        let database = try AppDatabase.onDisk(in: pasta)
        let container = AppContainer(
            launchArguments: ["-fixtures_latencia_ms", "0"], database: database, preferences: UserDefaultsPreferences(defaults: defaults)
        )
        // Pessoa antiga ainda abre, sem o total das emendas; o Dinheiro antigo conta como não salvo.
        let salva = try #require(await container.pessoaRepository.pessoaSalva("cam-1001"))
        #expect(salva.resumo?.cota?.centavos == 11_234_018)
        #expect(salva.resumo?.emendasEmpenhadas == nil)
        #expect(await container.dinheiroRepository.dinheiroSalvo("cam-1001") == nil)

        _ = try await container.pessoaRepository.revalidarPessoa("cam-1001", politica: .padrao)
        _ = try await container.dinheiroRepository.revalidarDinheiro("cam-1001", politica: .padrao)
        #expect(await container.pessoaRepository.pessoaSalva("cam-1001")?.resumo?.emendasEmpenhadas?.centavos == 840_000_000)
        #expect(await container.dinheiroRepository.dinheiroSalvo("cam-1001")?.emendas?.empenhadas.centavos == 840_000_000)

        #expect(try await database.seguidos().map(\.pessoaId) == ["cam-1002"])
        #expect(try await database.fila(tipo: "teste").map(\.alvoId) == ["cam-1002"])
        #expect(try await database.metadado("marca") == "1")
        #expect(container.ajustes.tema == .escuro)
        #expect(container.preferenciaDeUF.ufSalva() == "PE")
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
