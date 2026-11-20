import APIClient
import Database
import Domain
import Foundation

/// `PessoaRepository` com cache em SQLite (tabela `pessoa`) e revalidação na rede (`GET /v1/pessoas/{id}`).
public struct DefaultPessoaRepository: PessoaRepository {
    private let client: HTTPClient
    private let database: AppDatabase
    private let agora: @Sendable () -> Date

    public init(client: HTTPClient, database: AppDatabase, agora: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.database = database
        self.agora = agora
    }

    public func pessoaSalva(_ id: Pessoa.ID) async -> Pessoa? {
        // Cache ilegível (formato antigo, JSON corrompido) conta como "não salvo": a rede repõe.
        try? await database.pessoa(id: id.rawValue)?.pessoa()
    }

    public func revalidarPessoa(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> Pessoa {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.pessoa(id.rawValue, cachePolicy: politica.cachePolicy))
        }
        let pessoa = try Pessoa(dto: dto)
        let registro = try PessoaRecord(dto: dto, salvoEm: agora())
        try await noBanco { try await database.salvarPessoa(registro) }
        return pessoa
    }

    public func observarPessoa(_ id: Pessoa.ID) -> AsyncStream<Pessoa?> {
        database.observarPessoa(id: id.rawValue).mapeado { registro -> Pessoa?? in
            guard let registro else { return .some(nil) }
            return (try? registro.pessoa()).map { .some($0) }
        }
    }
}

extension PoliticaRede {
    var cachePolicy: EndpointCachePolicy {
        switch self {
        case .padrao: .padrao
        case .ignorarCache: .ignorarCache
        }
    }
}
