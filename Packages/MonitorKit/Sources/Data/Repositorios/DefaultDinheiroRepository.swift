import APIClient
import Database
import Domain
import Foundation

/// `DinheiroRepository` com cache em SQLite (tabela `dinheiro`) e revalidação na rede
/// (`GET /v1/pessoas/{id}/dinheiro`). Mesmo *stale-while-revalidate* do `DefaultPessoaRepository`.
public struct DefaultDinheiroRepository: DinheiroRepository {
    private let client: HTTPClient
    private let database: AppDatabase

    public init(client: HTTPClient, database: AppDatabase) {
        self.client = client
        self.database = database
    }

    public func dinheiroSalvo(_ id: Pessoa.ID) async -> DinheiroDaPessoa? {
        // Cache ilegível (formato antigo, JSON corrompido) conta como "não salvo": a rede repõe.
        try? await database.dinheiro(pessoaId: id.rawValue)?.dinheiro()
    }

    public func revalidarDinheiro(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> DinheiroDaPessoa {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.dinheiroDaPessoa(id.rawValue, cachePolicy: politica.cachePolicy))
        }
        let registro = try DinheiroRecord(dto: dto)
        try await noBanco { try await database.salvarDinheiro(registro) }
        return DinheiroDaPessoa(dto: dto)
    }

    public func observarDinheiro(_ id: Pessoa.ID) -> AsyncStream<DinheiroDaPessoa?> {
        database.observarDinheiro(pessoaId: id.rawValue).mapeado { registro -> DinheiroDaPessoa?? in
            guard let registro else { return .some(nil) }
            return (try? registro.dinheiro()).map { .some($0) }
        }
    }
}
