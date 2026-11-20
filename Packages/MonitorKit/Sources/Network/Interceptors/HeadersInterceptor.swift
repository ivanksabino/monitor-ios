import Foundation

/// Põe cabeçalhos fixos em toda chamada (sem sobrescrever o que o endpoint já definiu).
public struct HeadersInterceptor: Interceptor {
    public let headers: [String: String]

    public init(headers: [String: String]) {
        self.headers = headers
    }

    /// Cabeçalhos padrão do app: JSON, pt-BR e identificação da versão.
    public static func padrao(appVersion: String, platform: String = "ios") -> HeadersInterceptor {
        HeadersInterceptor(headers: [
            "Accept": "application/json",
            "Accept-Language": "pt-BR",
            "X-App-Version": appVersion,
            "X-App-Platform": platform,
        ])
    }

    public func intercept(
        _ request: URLRequest,
        context: RequestContext,
        next: InterceptorNext
    ) async throws -> HTTPResponse {
        var request = request
        for (field, value) in headers where request.value(forHTTPHeaderField: field) == nil {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return try await next(request, context)
    }
}
