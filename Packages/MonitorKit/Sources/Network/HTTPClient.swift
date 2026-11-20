import Foundation

/// Executa `Endpoint`s: monta a requisição, passa pela cadeia de interceptadores e pela fila
/// (`RequestScheduler`), e decodifica a resposta. Toda falha sai como `NetworkError`.
///
/// Ordem do caminho de uma chamada:
/// `send` → dedup (só GET sem corpo) → interceptadores (na ordem dada) → vaga do host + prioridade → transporte.
/// A vaga é pedida a cada tentativa, então a espera de um retry não ocupa vaga.
public actor HTTPClient {
    public nonisolated let baseURL: URL
    private let scheduler: RequestScheduler
    private let chain: InterceptorNext

    public init(
        baseURL: URL,
        transport: any HTTPTransport,
        interceptors: [any Interceptor] = [],
        scheduler: RequestScheduler = RequestScheduler()
    ) {
        self.baseURL = baseURL
        self.scheduler = scheduler
        chain = InterceptorChain.compose(interceptors) { request, context in
            try await scheduler.withSlot(host: request.url?.host() ?? "", priority: context.priority) {
                try await transport.send(request, priority: context.priority)
            }
        }
    }

    /// Faz a chamada e decodifica a resposta.
    ///
    /// Dedup: só GET sem corpo e com `cachePolicy == .padrao`. Um `.ignorarCache` (pull-to-refresh)
    /// nunca entra num voo que pode ser respondido pelo `URLCache`: sempre vai à rede.
    ///
    /// - Parameter priority: sobrescreve a prioridade do endpoint. **Num GET deduplicado, vale a de quem
    ///   chegou primeiro**: quem entra num voo herda a posição dele na fila (não há elevação de prioridade).
    ///   Na prática, a mesma tela pede o mesmo recurso com a mesma prioridade.
    public func send<Response>(
        _ endpoint: Endpoint<Response>,
        priority: RequestPriority? = nil
    ) async throws(NetworkError) -> Response {
        let request = try endpoint.makeRequest(baseURL: baseURL)
        let context = RequestContext(method: endpoint.method, priority: priority ?? endpoint.priority)
        let chain = self.chain

        let response: HTTPResponse
        do {
            if endpoint.method == .get, endpoint.body == nil, endpoint.cachePolicy == .padrao {
                response = try await scheduler.deduplicated(key: Self.dedupKey(for: request)) {
                    try await chain(request, context)
                }
            } else {
                response = try await chain(request, context)
            }
        } catch {
            throw NetworkError.from(error)
        }

        guard response.isSuccess else {
            throw .http(HTTPFailure(
                status: response.status,
                erro: APIErrorBody.decode(from: response.data),
                retryAfter: response.retryAfter()
            ))
        }
        return try Self.decode(Response.self, from: response.data)
    }

    /// Chave de dedup: método + URL completa (query e cursor inclusos) + cabeçalhos do endpoint.
    static func dedupKey(for request: URLRequest) -> String {
        let headers = (request.allHTTPHeaderFields ?? [:])
            .sorted { $0.key.lowercased() < $1.key.lowercased() }
            .map { "\($0.key.lowercased())=\($0.value)" }
            .joined(separator: "&")
        return "\(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "") \(headers)"
    }

    static func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws(NetworkError) -> Response {
        if let empty = EmptyResponse() as? Response { return empty }
        do {
            return try JSONDecoder.api.decode(Response.self, from: data)
        } catch {
            throw .decodificacao(String(describing: error))
        }
    }
}

extension JSONDecoder {
    /// Decodificador do contrato: chaves em snake_case e datas ISO 8601 com fuso.
    public static var api: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
