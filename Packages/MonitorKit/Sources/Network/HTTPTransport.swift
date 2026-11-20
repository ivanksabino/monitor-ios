import Foundation
import Synchronization

/// Último elo da cadeia: põe a requisição na rede.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest, priority: RequestPriority) async throws -> HTTPResponse
}

/// Transporte sobre `URLSession`, com a `TransportSecurity` aplicada pelo delegate da sessão.
///
/// Cada chamada vira uma `URLSessionDataTask` com `priority` vinda da fila; cancelar a tarefa Swift
/// cancela a tarefa HTTP na hora.
public final class URLSessionTransport: HTTPTransport {
    public let session: URLSession
    private let delegate: SessionDelegate

    /// - Parameters:
    ///   - security: pinning/mTLS. O app passa `.default` (desligado).
    ///   - identityProvider: de onde vem a identidade de cliente quando o mTLS estiver ligado.
    ///   - configure: ajustes na `URLSessionConfiguration` (ex.: registrar `FixtureURLProtocol` em Debug).
    public init(
        security: TransportSecurity = .default,
        identityProvider: any ClientIdentityProvider = KeychainClientIdentityProvider(),
        configure: (URLSessionConfiguration) -> Void = { _ in }
    ) {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = 6
        configure(configuration)
        let delegate = SessionDelegate(evaluator: TransportSecurityEvaluator(security: security, identityProvider: identityProvider))
        self.delegate = delegate
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    public func send(_ request: URLRequest, priority: RequestPriority) async throws -> HTTPResponse {
        let handle = TaskHandle()
        let delegate = self.delegate
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HTTPResponse, any Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    let refused = handle.taskIdentifier.map(delegate.takeSecurityRefusal) ?? false
                    if let error {
                        continuation.resume(throwing: Self.map(error, refusedBySecurity: refused, cancelledByCaller: handle.isCancelled))
                    } else if let http = response as? HTTPURLResponse {
                        continuation.resume(returning: HTTPResponse(data: data ?? Data(), response: http))
                    } else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                    }
                }
                task.priority = priority.urlSessionTaskPriority
                // Liga antes do `resume`: a conclusão sempre enxerga o identificador da tarefa.
                let alreadyCancelled = handle.attach(task)
                task.resume()
                if alreadyCancelled { task.cancel() }
            }
        } onCancel: {
            handle.cancel()
        }
    }

    /// Recusa da segurança de transporte chega do `URLSession` como `URLError.cancelled`;
    /// se não fomos nós que cancelamos, ela vira `.serverCertificateUntrusted` (→ `.segurancaTransporte`).
    static func map(_ error: any Error, refusedBySecurity: Bool, cancelledByCaller: Bool) -> any Error {
        guard refusedBySecurity, !cancelledByCaller, (error as? URLError)?.code == .cancelled else { return error }
        return URLError(.serverCertificateUntrusted)
    }

    /// Liga o cancelamento da tarefa Swift à `URLSessionTask`, mesmo se ele chegar antes da tarefa existir.
    private final class TaskHandle: Sendable {
        private struct State {
            var task: URLSessionTask?
            var cancelled = false
        }

        private let state = Mutex(State())

        /// Guarda a tarefa; devolve `true` se o cancelamento já tinha chegado.
        func attach(_ task: URLSessionTask) -> Bool {
            state.withLock { state in
                state.task = task
                return state.cancelled
            }
        }

        var taskIdentifier: Int? { state.withLock { $0.task?.taskIdentifier } }
        var isCancelled: Bool { state.withLock { $0.cancelled } }

        func cancel() {
            let task = state.withLock { state in
                state.cancelled = true
                return state.task
            }
            task?.cancel()
        }
    }
}
