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
/// | `GET /v1/bancada?uf={UF}&casa={casa}[&cursor={c}]` | `bancada_{UF}_{casa}_{c}.json` (sem cursor = `p1`); UF válida sem arquivo → bancada vazia; UF ou casa inválida → `400` |
/// | `GET /v1/busca?q={termo}` | `busca_{termo normalizado}.json`, senão `busca__vazio.json`; `q` com menos de 2 caracteres → `400` |
/// | `GET /v1/entenda` | `entenda.json` |
/// | `GET /v1/entenda/leituras/{id}` | `leitura_{id}.json` (id inexistente → 404) |
///
/// Rota ou arquivo inexistente → `nil` (o `FixtureURLProtocol` responde 404 no formato do contrato).
public struct APIFixtureResolver: FixtureResolver {
    /// Chave de Debug `fixtures_dinheiro` (D-21, D-31): mesmo nome e valores no Android.
    public enum VarianteDinheiro: String, Sendable, Hashable, CaseIterable {
        /// `dinheiro_{id}.json`.
        case padrao
        /// `dinheiro_{id}_vazio.json` (se não existir, cai no `dinheiro_{id}.json`).
        case vazio
        /// `dinheiro_{id}_parcial.json`: bloco ausente e fornecedor com CPF (D-41, D-42; se não existir, cai no
        /// `dinheiro_{id}.json`).
        case parcial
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
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let cursor = queryItems.first { $0.name == "cursor" }?.value

        let path = Array(segments.dropFirst())
        switch (method, path.count) {
        case (.get, 1) where path[0] == "seguindo":
            return json("seguindo.json", store)
        case (.get, 1) where path[0] == "bancada":
            return respostaBancada(queryItems, cursor: cursor, store)
        case (.get, 1) where path[0] == "busca":
            return respostaBusca(queryItems.first { $0.name == "q" }?.value ?? "", store)
        case (.get, 1) where path[0] == "entenda":
            return json("entenda.json", store)
        case (.get, 3) where path[0] == "entenda" && path[1] == "leituras":
            return json("leitura_\(path[2]).json", store)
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
        case .parcial:
            return json("dinheiro_\(id)_parcial.json", store) ?? json("dinheiro_\(id).json", store)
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

    // MARK: - Explorar

    /// `bancada_{UF}_{casa}_{p1|p2…}.json`. UF válida (uma das 27) sem arquivo na primeira página → bancada vazia
    /// (`total: 0`); cursor sem arquivo → 404, como os posts (D-32).
    private func respostaBancada(_ query: [URLQueryItem], cursor: String?, _ store: FixtureStore) -> FixtureResponse? {
        let uf = query.first { $0.name == "uf" }?.value ?? ""
        let casa = query.first { $0.name == "casa" }?.value ?? ""
        guard Self.siglasUF.contains(uf), ["camara", "senado"].contains(casa) else {
            return .erro(status: 400, codigo: "parametro_invalido", mensagem: "UF ou casa inválida")
        }
        let pagina = cursor ?? "p1"
        guard Self.isSafe(pagina) else { return nil }
        if let arquivo = json("bancada_\(uf)_\(casa)_\(pagina).json", store) { return arquivo }
        guard cursor == nil else { return nil }
        let vazia: [String: Any] = ["uf": uf, "casa": casa, "total": 0, "itens": [Any](), "proximo_cursor": NSNull()]
        return (try? JSONSerialization.data(withJSONObject: vazia, options: [.sortedKeys])).map { FixtureResponse.json($0) }
    }

    /// `busca_{termo}.json` com o termo normalizado; sem arquivo → `busca__vazio.json` (`itens: []`).
    private func respostaBusca(_ termo: String, _ store: FixtureStore) -> FixtureResponse? {
        guard termo.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
            return .erro(status: 400, codigo: "parametro_invalido", mensagem: "Termo de busca com menos de 2 caracteres")
        }
        let normalizado = Self.normalizarTermo(termo)
        if Self.isSafe(normalizado), let arquivo = json("busca_\(normalizado).json", store) { return arquivo }
        return json("busca__vazio.json", store)
    }

    /// Minúsculas, sem acento, espaços → `_` (`api.md` § Explorar): "Paraíba" → "paraiba", "Ana  Ribeiro" → "ana_ribeiro".
    static func normalizarTermo(_ termo: String) -> String {
        termo
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: "_")
    }

    /// As 27 UFs (o resolver não importa o Domain).
    static let siglasUF: Set<String> = [
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA",
        "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    ]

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
