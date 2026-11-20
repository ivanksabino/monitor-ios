#if DEBUG
import Foundation
import Network

/// Tabela de rotas do `api.md` → arquivos de `contracts/fixtures`.
///
/// | Rota | Fixture |
/// |---|---|
/// | `GET /v1/seguindo` | `seguindo.json` |
/// | `GET /v1/pessoas/{id}` | `pessoa_{id}.json` |
/// | `GET /v1/pessoas/{id}/posts` | `posts_{id}_p1.json` |
/// | `GET /v1/pessoas/{id}/posts?cursor={c}` | `posts_{id}_{c}.json` |
/// | `POST`/`DELETE /v1/seguindo/{id}` | `204` |
///
/// Rota ou arquivo inexistente → `nil` (o `FixtureURLProtocol` responde 404 no formato do contrato).
public struct APIFixtureResolver: FixtureResolver {
    public init() {}

    public func response(for request: URLRequest, store: FixtureStore) -> FixtureResponse? {
        guard let url = request.url,
              let method = request.httpMethod.flatMap(HTTPMethod.init(rawValue:))
        else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.first == "v1", segments.dropFirst().allSatisfy(Self.isSafe) else { return nil }
        let cursor = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "cursor" }?.value

        let path = Array(segments.dropFirst())
        switch (method, path.count) {
        case (.get, 1) where path[0] == "seguindo":
            return json("seguindo.json", store)
        case (.get, 2) where path[0] == "pessoas":
            return json("pessoa_\(path[1]).json", store)
        case (.get, 3) where path[0] == "pessoas" && path[2] == "posts":
            let page = cursor ?? "p1"
            guard Self.isSafe(page) else { return nil }
            return json("posts_\(path[1])_\(page).json", store)
        case (.post, 2) where path[0] == "seguindo", (.delete, 2) where path[0] == "seguindo":
            return .noContent
        default:
            return nil
        }
    }

    private func json(_ name: String, _ store: FixtureStore) -> FixtureResponse? {
        store.data(named: name).map { FixtureResponse.json($0) }
    }

    /// Só letras, dígitos, `-` e `_`: nada de `..` ou barra virando caminho de arquivo.
    static func isSafe(_ segment: String) -> Bool {
        !segment.isEmpty && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}
#endif
