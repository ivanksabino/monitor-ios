import Foundation

// Endpoints do `contracts/api.md`, como membros estáticos de `Endpoint`, para o uso ficar
// `try await client.send(.postsDaPessoa(id, cursor: c), priority: .alta)`.
// Ids são opacos: entram no caminho como um segmento só (`Endpoint.segmento`, que codifica até `/`).

extension Endpoint where Response == SeguindoDTO {
    /// `GET /v1/seguindo`.
    public static var seguindo: Self { Endpoint(path: "/v1/seguindo") }
}

extension Endpoint where Response == PessoaDTO {
    /// `GET /v1/pessoas/{id}`.
    public static func pessoa(_ id: String, cachePolicy: EndpointCachePolicy = .padrao) -> Self {
        Endpoint(path: "/v1/pessoas/\(segmento(id))", cachePolicy: cachePolicy)
    }
}

extension Endpoint where Response == PaginaPostsDTO {
    /// `GET /v1/pessoas/{id}/posts?cursor={cursor}`. Sem cursor = primeira página.
    /// Página seguinte sai em `utilidade` (a tela visível vem antes).
    public static func postsDaPessoa(_ id: String, cursor: String?, cachePolicy: EndpointCachePolicy = .padrao) -> Self {
        Endpoint(
            path: "/v1/pessoas/\(segmento(id))/posts",
            query: [URLQueryItem(name: "cursor", value: cursor)],
            priority: cursor == nil ? .alta : .utilidade,
            cachePolicy: cachePolicy
        )
    }
}

extension Endpoint where Response == EmptyResponse {
    /// `POST /v1/seguindo/{id}` → `204`.
    public static func seguir(_ id: String) -> Self {
        Endpoint(path: "/v1/seguindo/\(segmento(id))", method: .post)
    }

    /// `DELETE /v1/seguindo/{id}` → `204`.
    public static func deixarDeSeguir(_ id: String) -> Self {
        Endpoint(path: "/v1/seguindo/\(segmento(id))", method: .delete)
    }
}


extension Endpoint where Response == DinheiroDTO {
    /// `GET /v1/pessoas/{id}/dinheiro` (seção Dinheiro do Perfil; sem paginação).
    public static func dinheiroDaPessoa(_ id: String, cachePolicy: EndpointCachePolicy = .padrao) -> Self {
        Endpoint(path: "/v1/pessoas/\(segmento(id))/dinheiro", cachePolicy: cachePolicy)
    }
}
