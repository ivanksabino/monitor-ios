import Analytics
import Foundation
import Network
import Synchronization

/// `Sleeper` que não espera: só registra os tempos pedidos.
public final class RecordingSleeper: Sleeper {
    private let recorded = Mutex<[TimeInterval]>([])

    public init() {}

    public var delays: [TimeInterval] { recorded.withLock { $0 } }

    public func sleep(seconds: TimeInterval) async throws {
        recorded.withLock { $0.append(seconds) }
        try Task.checkCancellation()
    }
}

/// Sink que guarda os eventos para o teste conferir.
public final class SpyAnalyticsSink: AnalyticsSink {
    private let recorded = Mutex<[AnalyticsEvent]>([])

    public init() {}

    public var events: [AnalyticsEvent] { recorded.withLock { $0 } }

    public func track(_ event: AnalyticsEvent) {
        recorded.withLock { $0.append(event) }
    }
}

/// Transporte que responde por uma função (sem fila nem espera).
public struct ClosureTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest, RequestPriority) async throws -> HTTPResponse

    public init(_ handler: @escaping @Sendable (URLRequest, RequestPriority) async throws -> HTTPResponse) {
        self.handler = handler
    }

    public func send(_ request: URLRequest, priority: RequestPriority) async throws -> HTTPResponse {
        try await handler(request, priority)
    }
}

extension HTTPResponse {
    /// Resposta pronta para testes.
    public static func stub(
        _ status: Int = 200,
        body: String = "{}",
        headers: [String: String] = [:],
        url: URL = URL(string: "https://teste.invalid")!
    ) -> HTTPResponse {
        HTTPResponse(
            data: Data(body.utf8),
            response: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        )
    }
}
