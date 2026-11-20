import Foundation
import os

/// Registra método, URL, status, tentativa e duração. Nunca registra corpo nem `Authorization`.
public struct LoggingInterceptor: Interceptor {
    private let logger: Logger

    public init(logger: Logger = Logger(subsystem: "dev.monitorcidadao.app", category: "Network")) {
        self.logger = logger
    }

    public func intercept(
        _ request: URLRequest,
        context: RequestContext,
        next: InterceptorNext
    ) async throws -> HTTPResponse {
        let method = request.httpMethod ?? "?"
        let url = Self.redacted(request.url)
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let response = try await next(request, context)
            let elapsed = start.duration(to: clock.now)
            logger.debug("\(method, privacy: .public) \(url, privacy: .public) → \(response.status) [tentativa \(context.attempt), \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)]")
            return response
        } catch {
            let elapsed = start.duration(to: clock.now)
            logger.error("\(method, privacy: .public) \(url, privacy: .public) ✕ \(String(describing: NetworkError.from(error)), privacy: .public) [tentativa \(context.attempt), \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)]")
            throw error
        }
    }

    /// Só host e caminho; a query pode carregar dado do usuário.
    static func redacted(_ url: URL?) -> String {
        guard let url else { return "<sem url>" }
        return "\(url.host() ?? "")\(url.path())"
    }
}
