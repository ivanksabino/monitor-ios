import Foundation
@testable import Network
import Testing
import TestSupport

@Suite("Retry: só idempotente, com backoff + jitter e Retry-After")
struct RetryInterceptorTests {
    private func client(
        sleeper: RecordingSleeper,
        policy: RetryPolicy = RetryPolicy(),
        now: @escaping @Sendable () -> Date = { Date() },
        respond: @escaping @Sendable (Int) throws -> HTTPResponse
    ) -> (HTTPClient, Counter) {
        let calls = Counter()
        let transport = ClosureTransport { _, _ in try respond(calls.increment()) }
        let retry = RetryInterceptor(policy: policy, sleeper: sleeper, jitter: { 0.5 }, now: now)
        return (HTTPClient(baseURL: baseURL, transport: transport, interceptors: [retry]), calls)
    }

    @Test("GET com 503 repete e devolve o sucesso seguinte")
    func getRepeteEmErroDeServidor() async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { call in
            call == 1 ? .stub(503) : .stub(200, body: #"{"valor":"ok"}"#)
        }

        let eco = try await client.send(.eco())

        #expect(eco == Eco(valor: "ok"))
        #expect(calls.count == 2)
        // tentativa 1: teto 0,5 s; equal jitter com 0,5 → 0,25 + 0,125
        #expect(sleeper.delays == [0.375])
    }

    @Test("POST com 503 não repete", arguments: [HTTPMethod.post, .patch])
    func naoIdempotenteNaoRepete(method: HTTPMethod) async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { _ in .stub(503) }

        await #expect(throws: NetworkError.http(HTTPFailure(status: 503))) {
            try await client.send(.eco(method: method))
        }
        #expect(calls.count == 1)
        #expect(sleeper.delays.isEmpty)
    }

    @Test("PUT e DELETE são idempotentes e repetem", arguments: [HTTPMethod.put, .delete, .head])
    func idempotentesRepetem(method: HTTPMethod) async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { call in
            call == 1 ? .stub(502) : .stub(200, body: #"{"valor":"ok"}"#)
        }

        _ = try await client.send(.eco(method: method))
        #expect(calls.count == 2)
    }

    @Test("429 com Retry-After em segundos espera o tempo pedido")
    func respeitaRetryAfterEmSegundos() async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { call in
            call == 1 ? .stub(429, headers: ["Retry-After": "7"]) : .stub(200, body: #"{"valor":"ok"}"#)
        }

        _ = try await client.send(.eco())

        #expect(calls.count == 2)
        #expect(sleeper.delays == [7])
    }

    @Test("Retry-After como data HTTP vira a diferença até agora")
    func respeitaRetryAfterComoData() async throws {
        let agora = Date(timeIntervalSince1970: 1_800_000_000)
        let daqui12s = agora.addingTimeInterval(12)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let header = formatter.string(from: daqui12s)

        let sleeper = RecordingSleeper()
        let (client, _) = client(sleeper: sleeper, now: { agora }) { call in
            call == 1 ? .stub(503, headers: ["Retry-After": header]) : .stub(200, body: #"{"valor":"ok"}"#)
        }

        _ = try await client.send(.eco())
        #expect(sleeper.delays == [12])
    }

    @Test("Retry-After acima do teto desiste e devolve o 429 com o valor")
    func retryAfterLongoDemaisNaoEspera() async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { _ in .stub(429, headers: ["Retry-After": "120"]) }

        await #expect(throws: NetworkError.http(HTTPFailure(status: 429, retryAfter: 120))) {
            try await client.send(.eco())
        }
        #expect(calls.count == 1)
        #expect(sleeper.delays.isEmpty)
    }

    @Test("Para no máximo de tentativas, com backoff crescente")
    func respeitaMaximoDeTentativas() async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper, policy: RetryPolicy(maxAttempts: 4)) { _ in .stub(500) }

        await #expect(throws: NetworkError.http(HTTPFailure(status: 500))) {
            try await client.send(.eco())
        }
        #expect(calls.count == 4)
        #expect(sleeper.delays == [0.375, 0.75, 1.5])
    }

    @Test("Falha transitória de transporte repete em GET e não em POST")
    func falhaDeTransporte() async throws {
        let sleeper = RecordingSleeper()
        let (getClient, getCalls) = client(sleeper: sleeper) { call in
            if call == 1 { throw URLError(.timedOut) }
            return .stub(200, body: #"{"valor":"ok"}"#)
        }
        _ = try await getClient.send(.eco())
        #expect(getCalls.count == 2)

        let (postClient, postCalls) = client(sleeper: RecordingSleeper()) { _ in throw URLError(.timedOut) }
        await #expect(throws: NetworkError.timeout) {
            try await postClient.send(.eco(method: .post))
        }
        #expect(postCalls.count == 1)
    }

    @Test("Falha determinística de transporte não repete", arguments: [
        URLError.Code.badURL, .unsupportedURL, .appTransportSecurityRequiresSecureConnection,
        .httpTooManyRedirects, .cannotDecodeContentData, .badServerResponse, .userAuthenticationRequired,
    ])
    func falhaDeterministicaNaoRepete(code: URLError.Code) async throws {
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { _ in throw URLError(code) }
        await #expect(throws: NetworkError.self) { try await client.send(.eco()) }
        #expect(calls.count == 1)
        #expect(sleeper.delays.isEmpty)
    }

    @Test("Erro que não é de rede (interceptador, token) não repete")
    func erroArbitrarioNaoRepete() async throws {
        struct FalhaDoRenovador: Error {}
        let sleeper = RecordingSleeper()
        let (client, calls) = client(sleeper: sleeper) { _ in throw FalhaDoRenovador() }
        await #expect(throws: NetworkError.self) { try await client.send(.eco()) }
        #expect(calls.count == 1)
        #expect(sleeper.delays.isEmpty)
    }

    @Test("Códigos transitórios repetem", arguments: [
        URLError.Code.networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet, .dnsLookupFailed,
    ])
    func transitoriosRepetem(code: URLError.Code) async throws {
        let (client, calls) = client(sleeper: RecordingSleeper()) { call in
            if call == 1 { throw URLError(code) }
            return .stub(200, body: #"{"valor":"ok"}"#)
        }
        _ = try await client.send(.eco())
        #expect(calls.count == 2)
    }

    @Test("404 não é repetível")
    func statusNaoRepetivel() async throws {
        let (client, calls) = client(sleeper: RecordingSleeper()) { _ in .stub(404) }
        await #expect(throws: NetworkError.self) { try await client.send(.eco()) }
        #expect(calls.count == 1)
    }

    @Test("Backoff respeita o teto e o jitter fica entre metade e o teto")
    func backoffComJitter() {
        let policy = RetryPolicy(baseDelay: 1, maxDelay: 5)
        #expect(policy.backoff(afterAttempt: 1, jitter: 0) == 0.5)
        #expect(policy.backoff(afterAttempt: 1, jitter: 1) == 1)
        #expect(policy.backoff(afterAttempt: 3, jitter: 0) == 2)
        #expect(policy.backoff(afterAttempt: 3, jitter: 1) == 4)
        #expect(policy.backoff(afterAttempt: 10, jitter: 1) == 5)
        #expect(policy.backoff(afterAttempt: 10, jitter: 0) == 2.5)
    }
}
