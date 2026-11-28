import APIClient
import Database
import Domain
import Foundation

/// `BancadaRepository` com as páginas guardadas na tabela `bancada` e a rede em `GET /v1/bancada`.
/// Mesmo *stale-while-revalidate* dos posts: a primeira página da rede recomeça o cache.
public struct DefaultBancadaRepository: BancadaRepository {
    private let client: HTTPClient
    private let database: AppDatabase
    private let agora: @Sendable () -> Date

    public init(client: HTTPClient, database: AppDatabase, agora: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.database = database
        self.agora = agora
    }

    public func bancadaSalva(uf: String, casa: Casa) async -> Bancada? {
        // Cache ilegível conta como "não salvo": a rede repõe.
        guard let paginas = try? await database.bancadaSalva(uf: uf, casa: casa.rawValue) else { return nil }
        return Bancada(paginas: paginas)
    }

    public func buscarBancada(uf: String, casa: Casa, cursor: String?, politica: PoliticaRede) async throws -> Bancada {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.bancada(uf: uf, casa: casa.rawValue, cursor: cursor, cachePolicy: politica.cachePolicy))
        }
        let registro = try BancadaPaginaRecord(dto: dto, uf: uf, casa: casa, cursor: cursor, salvoEm: agora())
        _ = try await noBanco { try await database.salvarPaginaBancada(registro) }
        return Bancada(dto: dto)
    }
}

/// `BuscaRepository` direto na rede (`GET /v1/busca`), sem cache: a busca é efêmera e o termo não fica no aparelho.
public struct DefaultBuscaRepository: BuscaRepository {
    private let client: HTTPClient

    public init(client: HTTPClient) {
        self.client = client
    }

    public func buscar(_ termo: String) async throws -> [PessoaComPresenca] {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.busca(termo))
        }
        return PessoaComPresenca.lista(dto.itens)
    }
}

extension PageSource where Item == PessoaComPresenca {
    /// Bancada de uma UF numa casa pelo repositório (cache na tabela `bancada` + rede), para a tela "Bancada".
    public static func bancada(uf: String, casa: Casa, repository: any BancadaRepository) -> Self {
        PageSource(
            cached: { await repository.bancadaSalva(uf: uf, casa: casa)?.pagina },
            fetch: { cursor, politica in
                try await repository.buscarBancada(uf: uf, casa: casa, cursor: cursor, politica: politica).pagina
            }
        )
    }
}
