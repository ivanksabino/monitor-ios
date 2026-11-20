import Foundation

/// Método HTTP. A idempotência decide se a cadeia pode repetir a chamada (RFC 9110 §9.2.2).
public enum HTTPMethod: String, Sendable, Hashable {
    case get = "GET"
    case head = "HEAD"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    public var isIdempotent: Bool {
        switch self {
        case .get, .head, .put, .delete: true
        case .post, .patch: false
        }
    }
}

/// Prioridade de uma chamada na fila do `RequestScheduler`.
/// - `alta`: o que a tela visível precisa agora.
/// - `utilidade`: próxima página, imagens, prefetch.
/// - `fundo`: sincronização que ninguém está olhando.
public enum RequestPriority: Int, Sendable, Hashable, Comparable, CaseIterable {
    case fundo = 0
    case utilidade = 1
    case alta = 2

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Valor repassado a `URLSessionTask.priority`.
    public var urlSessionTaskPriority: Float {
        switch self {
        case .alta: URLSessionTask.highPriority
        case .utilidade: URLSessionTask.defaultPriority
        case .fundo: URLSessionTask.lowPriority
        }
    }
}

/// Política de cache HTTP de um endpoint.
public enum EndpointCachePolicy: Sendable, Hashable {
    /// Segue os cabeçalhos de cache do servidor.
    case padrao
    /// Sempre vai à rede (ex.: pull-to-refresh).
    case ignorarCache

    var urlRequestPolicy: URLRequest.CachePolicy {
        switch self {
        case .padrao: .useProtocolCachePolicy
        case .ignorarCache: .reloadIgnoringLocalCacheData
        }
    }
}

/// Resposta vazia (ex.: `204 No Content`).
public struct EmptyResponse: Decodable, Sendable, Equatable {
    public init() {}
}

/// Descrição de uma chamada: caminho, método, query, corpo, tipo de retorno, prioridade e política de cache.
///
/// Endpoints concretos são declarados no `APIClient` como membros estáticos, para o uso ficar
/// `try await client.send(.postsDaPessoa(id, cursor: c), priority: .alta)`.
public struct Endpoint<Response: Decodable & Sendable>: Sendable {
    public var path: String
    public var method: HTTPMethod
    public var query: [URLQueryItem]
    public var headers: [String: String]
    public var body: Data?
    public var priority: RequestPriority
    public var cachePolicy: EndpointCachePolicy
    public var timeout: TimeInterval?

    public init(
        path: String,
        method: HTTPMethod = .get,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil,
        priority: RequestPriority = .alta,
        cachePolicy: EndpointCachePolicy = .padrao,
        timeout: TimeInterval? = nil
    ) {
        self.path = path
        self.method = method
        self.query = query
        self.headers = headers
        self.body = body
        self.priority = priority
        self.cachePolicy = cachePolicy
        self.timeout = timeout
    }

    /// Codifica `valor` como **um** segmento de caminho (inclusive `/`, que vira `%2F`). Use para ids opacos:
    /// `"/v1/pessoas/\(Endpoint.segmento(id))"`.
    public static func segmento(_ valor: String) -> String {
        valor.addingPercentEncoding(withAllowedCharacters: segmentoPermitido) ?? valor
    }

    private static var segmentoPermitido: CharacterSet {
        var permitidos = CharacterSet.urlPathAllowed
        permitidos.remove("/")
        return permitidos
    }

    /// Monta a `URLRequest` contra a URL base. Itens de query com valor `nil` são omitidos.
    /// `path` já vem codificado por segmento (ver `segmento(_:)`): `%XX` passa como está, e só o que não
    /// é permitido num caminho é codificado aqui.
    public func makeRequest(baseURL: URL) throws(NetworkError) -> URLRequest {
        var permitidos = CharacterSet.urlPathAllowed
        permitidos.insert("%")
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let codificado = path.addingPercentEncoding(withAllowedCharacters: permitidos),
              codificado.removingPercentEncoding != nil   // `%` solto (sem dois hex) não é caminho válido
        else { throw .urlInvalida(path) }
        let base = components.percentEncodedPath.hasSuffix("/")
            ? String(components.percentEncodedPath.dropLast()) : components.percentEncodedPath
        components.percentEncodedPath = base + (codificado.hasPrefix("/") ? codificado : "/" + codificado)
        let items = query.filter { $0.value != nil }
        components.queryItems = items.isEmpty ? nil : items
        guard let url = components.url else { throw .urlInvalida(path) }

        var request = URLRequest(url: url, cachePolicy: cachePolicy.urlRequestPolicy)
        request.httpMethod = method.rawValue
        request.httpBody = body
        if let timeout { request.timeoutInterval = timeout }
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        if body != nil, request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}
