#if DEBUG
import Foundation
import Network
import Synchronization

/// Tabela de rotas do `api.md` → arquivos de `contracts/fixtures`.
///
/// | Rota | Fixture |
/// |---|---|
/// | `GET /v1/seguindo` | `seguindo.json` |
/// | `GET /v1/pessoas/{id}` | `pessoa_{id}.json` |
/// | `GET /v1/pessoas/{id}/posts` | `posts_{id}_p1.json` |
/// | `GET /v1/pessoas/{id}/posts?cursor={c}` | `posts_{id}_{c}.json` |
/// | `POST`/`DELETE /v1/seguindo/{id}` | `204` |
/// | `GET /v1/pessoas/{id}/dinheiro` | `dinheiro_{id}.json` (variantes em `VarianteDinheiro`) |
///
/// Rota ou arquivo inexistente → `nil` (o `FixtureURLProtocol` responde 404 no formato do contrato).
public struct APIFixtureResolver: FixtureResolver {
    /// Chave de Debug `fixtures_dinheiro` (D-21, D-31): mesmo nome e valores no Android.
    public enum VarianteDinheiro: String, Sendable, Hashable, CaseIterable {
        /// `dinheiro_{id}.json`.
        case padrao
        /// `dinheiro_{id}_vazio.json` (se não existir, cai no `dinheiro_{id}.json`).
        case vazio
        /// A **primeira** chamada da rota no processo responde `503`; as seguintes, o arquivo normal.
        case falha1 = "falha_1"

        /// Lê o valor do launch argument (`-fixtures_dinheiro vazio`); desconhecido ou ausente → `.padrao`.
        public init(argumento: String?) {
            self = argumento.flatMap(VarianteDinheiro.init(rawValue:)) ?? .padrao
        }
    }

    public let dinheiro: VarianteDinheiro
    /// Estado do `falha_1`, compartilhado pelas cópias deste resolver (uma por sessão de fixtures).
    private let falhasPendentes: Contador

    public init(dinheiro: VarianteDinheiro = .padrao) {
        self.dinheiro = dinheiro
        falhasPendentes = Contador(dinheiro == .falha1 ? 1 : 0)
    }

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
        case (.get, 3) where path[0] == "pessoas" && path[2] == "dinheiro":
            return respostaDinheiro(path[1], store)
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

    private func respostaDinheiro(_ id: String, _ store: FixtureStore) -> FixtureResponse? {
        switch dinheiro {
        case .padrao:
            return json("dinheiro_\(id).json", store)
        case .vazio:
            return json("dinheiro_\(id)_vazio.json", store) ?? json("dinheiro_\(id).json", store)
        case .falha1:
            guard falhasPendentes.consumir() else { return json("dinheiro_\(id).json", store) }
            // `Retry-After` acima do teto do RetryInterceptor: a falha chega à tela numa chamada só
            // (sem ele, a repetição automática pegaria a segunda resposta e o "Tentar de novo" nunca apareceria).
            return .erro(
                status: 503, codigo: "falha_simulada", mensagem: "Falha simulada pelas fixtures (falha_1)",
                headers: ["Retry-After": "3600"]
            )
        }
    }

    private func json(_ name: String, _ store: FixtureStore) -> FixtureResponse? {
        store.data(named: name).map { FixtureResponse.json($0) }
    }

    /// Só letras, dígitos, `-` e `_`: nada de `..` ou barra virando caminho de arquivo.
    static func isSafe(_ segment: String) -> Bool {
        !segment.isEmpty && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Quantas respostas de falha ainda faltam (thread-safe; o `URLProtocol` responde fora da main thread).
    final class Contador: Sendable {
        private let restantes: Mutex<Int>

        init(_ restantes: Int) {
            self.restantes = Mutex(restantes)
        }

        /// `true` (e desconta uma) se ainda falta alguma falha.
        func consumir() -> Bool {
            restantes.withLock { restantes in
                guard restantes > 0 else { return false }
                restantes -= 1
                return true
            }
        }
    }
}
#endif
