import APIClient
import Database
import Domain
import Foundation
import Synchronization
import TestSupport

/// Pilha de rede real (URLSession → FixtureURLProtocol → HTTPClient) servindo `contracts/fixtures`,
/// mais um banco em memória. A configuração das fixtures é desta sessão (testes em paralelo não se misturam).
final class AmbienteDeTeste: Sendable {
    let client: HTTPClient
    let fixtures: FixtureSession
    let database: AppDatabase

    init(failAll: Bool = false) throws {
        let configuration = FixtureConfiguration(
            resolver: APIFixtureResolver(),
            store: ContractFixtures.store,
            latency: 0...0,
            failAll: failAll,
            hosts: [APIEnvironment.padrao.baseURL.host()!]
        )
        let sessao = Mutex<FixtureSession?>(nil)
        let transport = URLSessionTransport { configuracao in
            let registrada = FixtureURLProtocol.register(configuration, in: configuracao)
            sessao.withLock { $0 = registrada }
        }
        client = HTTPClient(baseURL: APIEnvironment.padrao.baseURL, transport: transport)
        fixtures = sessao.withLock { $0! }
        database = try AppDatabase.inMemory()
    }

    deinit {
        fixtures.unregister()
    }

    /// Liga/desliga o modo falha (toda chamada responde 503).
    func falhar(_ ligado: Bool) {
        fixtures.update { $0.failAll = ligado }
    }
}

enum Fixture {
    static func pagina(_ pessoa: String, _ pagina: Int) throws -> PaginaPosts {
        let dto = try JSONDecoder.api.decode(PaginaPostsDTO.self, from: ContractFixtures.data(named: "posts_\(pessoa)_p\(pagina).json"))
        return Pagina(dto: dto)
    }

    static func pessoaDTO(_ id: String) throws -> PessoaDTO {
        try JSONDecoder.api.decode(PessoaDTO.self, from: ContractFixtures.data(named: "pessoa_\(id).json"))
    }
}

/// Data ISO 8601 com fuso, para conferir as datas do contrato.
func iso(_ texto: String) -> Date {
    ISO8601DateFormatter().date(from: texto)!
}

extension AsyncStream {
    /// Lê `n` valores (ou menos, se o fluxo acabar).
    func primeiros(_ n: Int) async -> [Element] {
        var valores: [Element] = []
        for await valor in self {
            valores.append(valor)
            if valores.count == n { break }
        }
        return valores
    }
}
