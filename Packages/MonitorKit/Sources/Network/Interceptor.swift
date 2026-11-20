import Foundation

/// Resposta crua que atravessa a cadeia de interceptadores (qualquer status, inclusive erro).
public struct HTTPResponse: Sendable {
    public let data: Data
    public let response: HTTPURLResponse

    public init(data: Data, response: HTTPURLResponse) {
        self.data = data
        self.response = response
    }

    public var status: Int { response.statusCode }
    public var isSuccess: Bool { (200..<300).contains(status) }

    /// `Retry-After` em segundos. Aceita os dois formatos da RFC 9110: segundos ou data HTTP.
    public func retryAfter(now: Date = Date()) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let seconds = TimeInterval(raw) { return max(0, seconds) }
        guard let date = Self.httpDateFormatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()
}

/// O que um interceptador sabe sobre a chamada além da `URLRequest`.
public struct RequestContext: Sendable {
    public let method: HTTPMethod
    public let priority: RequestPriority
    /// Tentativa atual, começando em 1. O `RetryInterceptor` incrementa.
    public var attempt: Int

    public init(method: HTTPMethod, priority: RequestPriority, attempt: Int = 1) {
        self.method = method
        self.priority = priority
        self.attempt = attempt
    }
}

/// Próximo elo da cadeia.
public typealias InterceptorNext = @Sendable (URLRequest, RequestContext) async throws -> HTTPResponse

/// Elo da cadeia de rede: pode alterar a requisição, repetir, observar a resposta ou falhar.
///
/// A ordem de declaração é a ordem de execução na ida: o primeiro interceptador da lista
/// é o mais externo (vê a requisição primeiro e a resposta por último).
public protocol Interceptor: Sendable {
    func intercept(
        _ request: URLRequest,
        context: RequestContext,
        next: InterceptorNext
    ) async throws -> HTTPResponse
}

enum InterceptorChain {
    /// Compõe os interceptadores em volta do terminal (o transporte).
    static func compose(_ interceptors: [any Interceptor], terminal: @escaping InterceptorNext) -> InterceptorNext {
        interceptors.reversed().reduce(terminal) { next, interceptor in
            { request, context in
                try await interceptor.intercept(request, context: context, next: next)
            }
        }
    }
}
