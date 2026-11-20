import Foundation
import Network

/// Transporte falso controlado pelo teste: cada chamada fica pendente até o teste responder,
/// o que permite observar fila, prioridade, dedup e cancelamento de forma determinística.
public actor ControllableTransport: HTTPTransport {
    public struct Call: Sendable {
        public let id: Int
        public let request: URLRequest
        public let priority: RequestPriority
    }

    private var pending: [Int: (call: Call, continuation: CheckedContinuation<HTTPResponse, any Error>)] = [:]
    private var nextID = 0
    public private(set) var calls: [Call] = []
    public private(set) var cancelledCallIDs: [Int] = []

    public init() {}

    public nonisolated func send(_ request: URLRequest, priority: RequestPriority) async throws -> HTTPResponse {
        let id = await reserveID()
        return try await withTaskCancellationHandler {
            try await enqueue(id: id, request: request, priority: priority)
        } onCancel: {
            Task { await self.cancel(id: id) }
        }
    }

    private func reserveID() -> Int {
        nextID += 1
        return nextID
    }

    private func enqueue(id: Int, request: URLRequest, priority: RequestPriority) async throws -> HTTPResponse {
        try await withCheckedThrowingContinuation { continuation in
            let call = Call(id: id, request: request, priority: priority)
            calls.append(call)
            if Task.isCancelled {
                cancelledCallIDs.append(id)
                continuation.resume(throwing: URLError(.cancelled))
                return
            }
            pending[id] = (call, continuation)
        }
    }

    private func cancel(id: Int) {
        guard let entry = pending.removeValue(forKey: id) else { return }
        cancelledCallIDs.append(id)
        entry.continuation.resume(throwing: URLError(.cancelled))
    }

    // MARK: - Controle do teste

    /// Chamadas recebidas e ainda sem resposta, na ordem de chegada.
    public var pendingCalls: [Call] { pending.values.map(\.call).sorted { $0.id < $1.id } }

    /// Espera até haver `count` chamadas pendentes.
    public func waitForPending(_ count: Int, timeout: Duration = .seconds(5)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while pending.count < count {
            guard clock.now < deadline else { throw StubURLProtocol.StubTimeout() }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Espera até `count` chamadas terem sido canceladas.
    public func waitForCancelled(_ count: Int, timeout: Duration = .seconds(5)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while cancelledCallIDs.count < count {
            guard clock.now < deadline else { throw StubURLProtocol.StubTimeout() }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Responde uma chamada pendente.
    public func respond(
        to id: Int,
        status: Int = 200,
        body: Data = Data("{}".utf8),
        headers: [String: String] = [:]
    ) {
        guard let entry = pending.removeValue(forKey: id), let url = entry.call.request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        entry.continuation.resume(returning: HTTPResponse(data: body, response: response))
    }

    /// Faz uma chamada pendente falhar.
    public func fail(_ id: Int, with error: URLError.Code) {
        guard let entry = pending.removeValue(forKey: id) else { return }
        entry.continuation.resume(throwing: URLError(error))
    }
}
