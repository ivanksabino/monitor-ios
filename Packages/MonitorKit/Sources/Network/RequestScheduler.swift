import Foundation
import Synchronization

/// Prioridade que pode **subir** enquanto a chamada espera (nunca desce).
///
/// Usada quando várias pessoas compartilham a mesma chamada (dedup): um prefetch abre o voo em `utilidade`
/// e, se a tela visível pede a mesma URL em `alta`, a espera por vaga é promovida e a chamada sai em `alta`.
public final class SharedPriority: Sendable {
    private let storage: Mutex<RequestPriority>

    public init(_ priority: RequestPriority) {
        storage = Mutex(priority)
    }

    /// Prioridade atual (a maior já pedida).
    public var value: RequestPriority { storage.withLock { $0 } }

    /// Sobe para `priority` se ela for maior que a atual.
    public func raise(to priority: RequestPriority) {
        storage.withLock { $0 = max($0, priority) }
    }
}

/// Fila de chamadas de rede:
/// - **teto por host**: no máximo `maxConcurrentPerHost` chamadas no ar por host;
/// - **prioridade**: quando uma vaga abre, entra a espera de maior prioridade (FIFO dentro da mesma);
/// - **dedup**: chamadas com a mesma chave em voo viram uma só, e todas recebem o mesmo resultado;
/// - **cancelamento propagado**: quem cancela sai da espera na hora; quando o último interessado
///   numa chamada deduplicada cancela, a chamada de verdade (e a tarefa HTTP) é cancelada.
public actor RequestScheduler {
    public let maxConcurrentPerHost: Int

    public init(maxConcurrentPerHost: Int = 4) {
        precondition(maxConcurrentPerHost > 0, "o teto por host precisa ser positivo")
        self.maxConcurrentPerHost = maxConcurrentPerHost
    }

    // MARK: - Vagas por host

    private struct SlotWaiter {
        let id: UUID
        /// Lida na hora de escolher quem entra: uma espera promovida passa à frente.
        let priority: SharedPriority
        let sequence: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct HostState {
        var running = 0
        var waiting: [SlotWaiter] = []
    }

    private var hosts: [String: HostState] = [:]
    private var sequence: UInt64 = 0

    /// Quantas chamadas estão no ar para o host (para diagnóstico e teste).
    public func runningCount(host: String) -> Int { hosts[host]?.running ?? 0 }

    /// Quantas chamadas esperam vaga para o host (para diagnóstico e teste).
    public func waitingCount(host: String) -> Int { hosts[host]?.waiting.count ?? 0 }

    /// Roda `operation` ocupando uma vaga do host, respeitando teto e prioridade.
    public func withSlot<T: Sendable>(
        host: String,
        priority: RequestPriority,
        operation: @Sendable () async throws -> T
    ) async throws -> T {
        try await withSlot(host: host, priority: SharedPriority(priority), operation: operation)
    }

    /// Como `withSlot(host:priority:operation:)`, mas a prioridade pode subir enquanto espera a vaga
    /// (`SharedPriority.raise(to:)`); a escolha de quem entra usa o valor do momento em que a vaga abre.
    public func withSlot<T: Sendable>(
        host: String,
        priority: SharedPriority,
        operation: @Sendable () async throws -> T
    ) async throws -> T {
        try await acquireSlot(host: host, priority: priority)
        defer { releaseSlot(host: host) }
        try Task.checkCancellation()
        return try await operation()
    }

    private func acquireSlot(host: String, priority: SharedPriority) async throws {
        var state = hosts[host, default: HostState()]
        if state.running < maxConcurrentPerHost {
            state.running += 1
            hosts[host] = state
            return
        }

        let id = UUID()
        sequence += 1
        let order = sequence
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                hosts[host, default: HostState()].waiting.append(
                    SlotWaiter(id: id, priority: priority, sequence: order, continuation: continuation)
                )
            }
        } onCancel: {
            Task { await self.cancelSlotWaiter(host: host, id: id) }
        }
    }

    /// Libera a vaga: passa direto para a espera de maior prioridade, ou devolve ao host.
    private func releaseSlot(host: String) {
        guard var state = hosts[host] else { return }
        let priorities = state.waiting.map(\.priority.value)   // um retrato só: a escolha fica consistente
        if let index = state.waiting.indices.max(by: { lhs, rhs in
            let a = priorities[lhs], b = priorities[rhs]
            return a == b ? state.waiting[lhs].sequence > state.waiting[rhs].sequence : a < b
        }) {
            let next = state.waiting.remove(at: index)
            hosts[host] = state
            next.continuation.resume()          // a vaga é transferida; `running` não muda
        } else {
            state.running -= 1
            hosts[host] = state.running == 0 ? nil : state
        }
    }

    private func cancelSlotWaiter(host: String, id: UUID) {
        guard var state = hosts[host],
              let index = state.waiting.firstIndex(where: { $0.id == id }) else { return }
        let waiter = state.waiting.remove(at: index)
        hosts[host] = state
        waiter.continuation.resume(throwing: CancellationError())
    }

    // MARK: - Dedup

    private final class Flight {
        let id = UUID()
        var task: Task<Void, Never>?
        var waiters: [UUID: CheckedContinuation<HTTPResponse, any Error>] = [:]
    }

    private var flights: [String: Flight] = [:]

    /// Quantas chamadas deduplicadas estão em voo (para diagnóstico e teste).
    public var inFlightCount: Int { flights.count }

    /// Junta chamadas com a mesma `key` numa só. A chave precisa incluir tudo o que muda a resposta
    /// (método, URL completa com query/cursor e cabeçalhos relevantes).
    public func deduplicated(
        key: String,
        operation: @escaping @Sendable () async throws -> HTTPResponse
    ) async throws -> HTTPResponse {
        let flight: Flight
        if let existing = flights[key] {
            flight = existing
        } else {
            flight = Flight()
            flights[key] = flight
            let flightID = flight.id
            flight.task = Task {
                let result: Result<HTTPResponse, any Error>
                do { result = .success(try await operation()) } catch { result = .failure(error) }
                self.finishFlight(key: key, flightID: flightID, result: result)
            }
        }

        let waiterID = UUID()
        let flightID = flight.id
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HTTPResponse, any Error>) in
                flight.waiters[waiterID] = continuation
                if Task.isCancelled { cancelFlightWaiter(key: key, flightID: flightID, waiterID: waiterID) }
            }
        } onCancel: {
            Task { await self.cancelFlightWaiter(key: key, flightID: flightID, waiterID: waiterID) }
        }
    }

    private func finishFlight(key: String, flightID: UUID, result: Result<HTTPResponse, any Error>) {
        guard let flight = flights[key], flight.id == flightID else { return }
        flights[key] = nil
        let waiters = flight.waiters
        flight.waiters.removeAll()
        for continuation in waiters.values { continuation.resume(with: result) }
    }

    private func cancelFlightWaiter(key: String, flightID: UUID, waiterID: UUID) {
        guard let flight = flights[key], flight.id == flightID,
              let continuation = flight.waiters.removeValue(forKey: waiterID) else { return }
        continuation.resume(throwing: CancellationError())
        if flight.waiters.isEmpty {
            flights[key] = nil
            flight.task?.cancel()
        }
    }
}
