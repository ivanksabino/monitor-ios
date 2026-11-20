@testable import APIClient
import Foundation
import Network
import Testing
import TestSupport

/// O transporte de fixtures roda dentro da pilha real (URLSession → URLProtocol → cadeia → decodificação),
/// lendo os JSON direto de `contracts/fixtures`. A configuração do `FixtureURLProtocol` é por sessão
/// e o Swift Testing cria uma instância da suíte por teste, então os testes rodam em paralelo sem se misturar.
@Suite("Fixtures do api.md dentro da pilha de rede")
final class FixtureTransportTests {
    private struct PessoaDTO: Decodable, Sendable { let id: String; let nome: String; let iniciais: String }
    private struct PaginaDTO: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String; let tipo: String }
        let itens: [Item]
        let proximoCursor: String?
    }
    private struct SeguindoDTO: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String }
        let itens: [Item]
    }

    private let client: HTTPClient
    private let fixtures: FixtureSession

    init() {
        let feito = Self.makeClient()
        client = feito.0
        fixtures = feito.1
    }

    deinit {
        fixtures.unregister()
    }

    private static func makeClient(failAll: Bool = false) -> (HTTPClient, FixtureSession) {
        let configuration = FixtureConfiguration(
            resolver: APIFixtureResolver(),
            store: ContractFixtures.store,
            latency: 0...0.01,
            failAll: failAll,
            hosts: [APIEnvironment.padrao.baseURL.host()!]
        )
        var session: FixtureSession?
        let transport = URLSessionTransport { session = FixtureURLProtocol.register(configuration, in: $0) }
        return (HTTPClient(baseURL: APIEnvironment.padrao.baseURL, transport: transport), session!)
    }

    @Test("GET /v1/seguindo")
    func seguindo() async throws {
        let resposta = try await client.send(Endpoint<SeguindoDTO>(path: "/v1/seguindo"))
        #expect(resposta.itens.map(\.id) == ["cam-1001", "cam-1002", "sen-2001"])
    }

    @Test("GET /v1/pessoas/{id}", arguments: ["cam-1001", "cam-1002", "sen-2001"])
    func pessoa(id: String) async throws {
        let pessoa = try await client.send(Endpoint<PessoaDTO>(path: "/v1/pessoas/\(id)"))
        #expect(pessoa.id == id)
        #expect(!pessoa.nome.isEmpty)
    }

    @Test("Posts paginam por cursor até proximo_cursor nulo")
    func paginacaoPorCursor() async throws {
        var cursor: String?
        var paginas: [[String]] = []
        repeat {
            let query = cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? []
            let pagina = try await client.send(Endpoint<PaginaDTO>(path: "/v1/pessoas/cam-1001/posts", query: query))
            paginas.append(pagina.itens.map(\.id))
            cursor = pagina.proximoCursor
        } while cursor != nil && paginas.count < 10

        #expect(paginas.count == 3)
        #expect(Set(paginas.flatMap { $0 }).count == paginas.flatMap { $0 }.count)   // sem item repetido entre páginas
    }

    @Test("POST e DELETE /v1/seguindo/{id} devolvem 204")
    func seguirEDeixarDeSeguir() async throws {
        _ = try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo/cam-1001", method: .post))
        _ = try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo/cam-1001", method: .delete))
    }

    @Test("?fail=1 responde 503 com o corpo de erro do contrato")
    func modoFalhaPorChamada() async throws {
        let endpoint = Endpoint<EmptyResponse>(
            path: "/v1/seguindo/cam-1001", method: .post, query: [URLQueryItem(name: "fail", value: "1")]
        )
        do {
            _ = try await client.send(endpoint)
            Issue.record("deveria falhar")
        } catch {
            guard case .http(let falha) = error else { Issue.record("veio \(error)"); return }
            #expect(falha.status == 503)
            #expect(falha.erro?.codigo == "falha_simulada")
        }
    }

    @Test("Modo falha global derruba qualquer rota")
    func modoFalhaGlobal() async throws {
        fixtures.update { $0.failAll = true }

        await #expect(throws: NetworkError.self) {
            try await self.client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo/cam-1001", method: .post))
        }
    }

    @Test("Configuração é por sessão: modo falha numa não afeta a outra, nem em paralelo")
    func configuracaoPorSessao() async throws {
        let (falhando, sessaoFalhando) = Self.makeClient(failAll: true)
        defer { sessaoFalhando.unregister() }

        let client = self.client
        async let normal = client.send(Endpoint<SeguindoDTO>(path: "/v1/seguindo"))
        async let quebrado = Self.resultado { () async throws(NetworkError) -> SeguindoDTO in
            try await falhando.send(Endpoint<SeguindoDTO>(path: "/v1/seguindo"))
        }

        #expect(try await normal.itens.isEmpty == false)
        guard case .failure(.http(let falha)) = await quebrado else { Issue.record("deveria falhar"); return }
        #expect(falha.status == 503)
    }

    private static func resultado<T>(_ operation: () async throws(NetworkError) -> T) async -> Result<T, NetworkError> {
        do { return .success(try await operation()) } catch { return .failure(error) }
    }

    @Test("Sessão desregistrada deixa de ser atendida pelas fixtures")
    func desregistrar() {
        let configuration = URLSessionConfiguration.ephemeral
        let sessao = FixtureURLProtocol.register(
            FixtureConfiguration(resolver: APIFixtureResolver(), store: ContractFixtures.store), in: configuration
        )
        var request = URLRequest(url: APIEnvironment.padrao.baseURL.appending(path: "v1/seguindo"))
        for (campo, valor) in configuration.httpAdditionalHeaders as? [String: String] ?? [:] {
            request.setValue(valor, forHTTPHeaderField: campo)
        }
        #expect(FixtureURLProtocol.canInit(with: request))
        sessao.unregister()
        #expect(!FixtureURLProtocol.canInit(with: request))
        #expect(sessao.configuration == nil)
    }

    @Test("Rota ou arquivo inexistente responde 404 no formato do contrato", arguments: [
        "/v1/pessoas/nao-existe", "/v1/desconhecida", "/v1/pessoas/cam-1001/posts?cursor=p9",
    ])
    func semFixture(caminho: String) async throws {
        let partes = caminho.split(separator: "?", maxSplits: 1)
        let query = partes.count > 1
            ? [URLQueryItem(name: "cursor", value: String(partes[1].dropFirst("cursor=".count)))]
            : []
        do {
            _ = try await client.send(Endpoint<EmptyResponse>(path: String(partes[0]), method: .post, query: query))
            _ = try await client.send(Endpoint<PessoaDTO>(path: String(partes[0]), query: query))
            Issue.record("deveria falhar")
        } catch {
            guard case .http(let falha) = error else { Issue.record("veio \(error)"); return }
            #expect(falha.status == 404)
            #expect(falha.erro?.codigo == "nao_encontrado")
        }
    }
}

@Suite("Tabela de rotas das fixtures")
struct APIFixtureResolverTests {
    private func request(_ method: String, _ path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.monitorcidadao.invalid\(path)")!)
        request.httpMethod = method
        return request
    }

    @Test("Caminho com tentativa de sair da pasta não vira arquivo")
    func caminhoSeguro() {
        let resolver = APIFixtureResolver()
        #expect(resolver.response(for: request("GET", "/v1/pessoas/..%2Fsegredo"), store: ContractFixtures.store) == nil)
        #expect(resolver.response(for: request("GET", "/v1/pessoas/cam-1001/posts?cursor=../x"), store: ContractFixtures.store) == nil)
        #expect(!APIFixtureResolver.isSafe(".."))
        #expect(APIFixtureResolver.isSafe("cam-1001"))
    }

    @Test("Método errado não casa com a rota")
    func metodoErrado() {
        let resolver = APIFixtureResolver()
        #expect(resolver.response(for: request("POST", "/v1/pessoas/cam-1001"), store: ContractFixtures.store) == nil)
        #expect(resolver.response(for: request("GET", "/v1/seguindo/cam-1001"), store: ContractFixtures.store) == nil)
    }

    @Test("Toda fixture do contrato é JSON válido")
    func fixturesSaoJSON() throws {
        let arquivos = try FileManager.default.contentsOfDirectory(at: ContractFixtures.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(arquivos.count >= 10)
        for arquivo in arquivos {
            #expect(throws: Never.self) { try JSONSerialization.jsonObject(with: Data(contentsOf: arquivo)) }
        }
    }
}
