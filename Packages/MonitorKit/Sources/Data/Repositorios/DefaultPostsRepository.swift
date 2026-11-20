import APIClient
import Database
import Domain
import Foundation

/// `PostsRepository` com as páginas guardadas em `feed_pagina` + `post` e a rede em
/// `GET /v1/pessoas/{id}/posts?cursor=`.
public struct DefaultPostsRepository: PostsRepository {
    private let client: HTTPClient
    private let database: AppDatabase
    private let agora: @Sendable () -> Date

    public init(client: HTTPClient, database: AppDatabase, agora: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.database = database
        self.agora = agora
    }

    /// Chave da lista de posts de uma pessoa em `feed_pagina.dono`.
    static func dono(_ pessoa: Pessoa.ID) -> String { "pessoa:\(pessoa.rawValue)" }

    public func postsSalvos(de pessoa: Pessoa.ID) async -> PaginaPosts? {
        guard let salvo = try? await database.feedSalvo(dono: Self.dono(pessoa)) else { return nil }
        let posts = salvo.posts.compactMap { try? $0.post() }
        return Pagina(itens: posts, proximoCursor: salvo.proximoCursor)
    }

    public func buscarPosts(de pessoa: Pessoa.ID, cursor: String?, politica: PoliticaRede) async throws -> PaginaPosts {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.postsDaPessoa(pessoa.rawValue, cursor: cursor, cachePolicy: politica.cachePolicy))
        }
        let salvoEm = agora()
        let registros = try dto.itens.map { dto throws(AppError) in try PostRecord(dto: dto, salvoEm: salvoEm) }
        _ = try await noBanco {
            try await database.salvarPagina(
                dono: Self.dono(pessoa), cursor: cursor, proximoCursor: dto.proximoCursor, posts: registros, salvoEm: salvoEm
            )
        }
        return Pagina(dto: dto)
    }

    public func postSalvo(_ id: Post.ID) async -> Post? {
        (try? await database.post(id: id.rawValue)).flatMap { try? $0.post() }
    }

    public func observarPosts(de pessoa: Pessoa.ID) -> AsyncStream<[Post]> {
        database.observarPosts(dono: Self.dono(pessoa)).mapeado { registros in
            registros.compactMap { try? $0.post() }
        }
    }
}
