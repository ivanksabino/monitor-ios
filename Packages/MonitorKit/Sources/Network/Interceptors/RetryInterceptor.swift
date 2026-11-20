import Foundation

/// Espera assíncrona injetável (testes usam uma que só registra o tempo pedido).
public protocol Sleeper: Sendable {
    func sleep(seconds: TimeInterval) async throws
}

/// Espera real, cancelável pela tarefa.
public struct TaskSleeper: Sleeper {
    public init() {}
    public func sleep(seconds: TimeInterval) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(for: .seconds(seconds))
    }
}

/// Regras de repetição.
public struct RetryPolicy: Sendable {
    /// Total de tentativas, contando a primeira.
    public var maxAttempts: Int
    /// Espera base do backoff exponencial (segundos).
    public var baseDelay: TimeInterval
    /// Teto de uma espera de backoff.
    public var maxDelay: TimeInterval
    /// `Retry-After` acima disto: desiste e devolve a resposta (não prende a tela).
    public var maxRetryAfter: TimeInterval
    /// Status que valem nova tentativa.
    public var retryableStatuses: Set<Int>

    public init(
        maxAttempts: Int = 3,
        baseDelay: TimeInterval = 0.5,
        maxDelay: TimeInterval = 8,
        maxRetryAfter: TimeInterval = 30,
        retryableStatuses: Set<Int> = [408, 429, 500, 502, 503, 504]
    ) {
        self.maxAttempts = maxAttempts
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
        self.maxRetryAfter = maxRetryAfter
        self.retryableStatuses = retryableStatuses
    }

    /// Backoff exponencial com *equal jitter*: metade fixa + metade aleatória do teto da tentativa.
    /// - Parameters:
    ///   - attempt: tentativa que acabou de falhar (1 = primeira).
    ///   - jitter: valor em `0..<1`.
    public func backoff(afterAttempt attempt: Int, jitter: Double) -> TimeInterval {
        let exponent = Double(max(0, attempt - 1))
        let cap = min(maxDelay, baseDelay * pow(2, exponent))
        let unit = min(max(jitter, 0), 1)
        return cap / 2 + unit * cap / 2
    }
}

/// Repete chamadas **só** de métodos idempotentes, em falha transitória ou status repetível,
/// com backoff + jitter e respeitando `Retry-After` quando o servidor manda.
public struct RetryInterceptor: Interceptor {
    private let policy: RetryPolicy
    private let sleeper: any Sleeper
    private let jitter: @Sendable () -> Double
    private let now: @Sendable () -> Date

    public init(
        policy: RetryPolicy = RetryPolicy(),
        sleeper: any Sleeper = TaskSleeper(),
        jitter: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.policy = policy
        self.sleeper = sleeper
        self.jitter = jitter
        self.now = now
    }

    public func intercept(
        _ request: URLRequest,
        context: RequestContext,
        next: InterceptorNext
    ) async throws -> HTTPResponse {
        var context = context
        let canRetry = context.method.isIdempotent

        while true {
            let wait: TimeInterval
            do {
                let response = try await next(request, context)
                guard canRetry,
                      context.attempt < policy.maxAttempts,
                      policy.retryableStatuses.contains(response.status)
                else { return response }

                if let retryAfter = response.retryAfter(now: now()) {
                    guard retryAfter <= policy.maxRetryAfter else { return response }
                    wait = retryAfter
                } else {
                    wait = policy.backoff(afterAttempt: context.attempt, jitter: jitter())
                }
            } catch {
                guard canRetry, context.attempt < policy.maxAttempts, NetworkError.isTransient(error) else {
                    throw error
                }
                wait = policy.backoff(afterAttempt: context.attempt, jitter: jitter())
            }

            try await sleeper.sleep(seconds: wait)
            try Task.checkCancellation()
            context.attempt += 1
        }
    }
}
