import Foundation
@testable import Network
import Testing
import TestSupport

@Suite("Fila: dedup, prioridade, teto por host e cancelamento")
struct RequestSchedulerTests {
    // MARK: - Dedup

    @Test("Dois GET idênticos em voo viram uma chamada só, e os dois recebem o resultado")
    func dedupDeGetIdentico() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        async let primeiro = client.send(.eco(cursor: "p2"))
        async let segundo = client.send(.eco(cursor: "p2"))
        try await transport.waitForPending(1)
        try await Task.sleep(for: .milliseconds(50))   // dá tempo do segundo chegar e se juntar
        let pendentes = await transport.pendingCalls
        #expect(pendentes.count == 1)

        await transport.respond(to: pendentes[0].id, body: ecoBody("p2"))
        let (a, b) = try await (primeiro, segundo)

        #expect(a == Eco(valor: "p2"))
        #expect(b == Eco(valor: "p2"))
        #expect(await transport.calls.count == 1)
    }

    @Test("Cursores diferentes não se misturam: duas chamadas, cada uma com a sua resposta")
    func dedupNaoMisturaCursores() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        async let pagina2 = client.send(.eco(cursor: "p2"))
        async let pagina3 = client.send(.eco(cursor: "p3"))
        try await transport.waitForPending(2)

        for call in await transport.pendingCalls {
            let cursor = URLComponents(url: call.request.url!, resolvingAgainstBaseURL: false)!
                .queryItems!.first { $0.name == "cursor" }!.value!
            await transport.respond(to: call.id, body: ecoBody(cursor))
        }
        let (a, b) = try await (pagina2, pagina3)

        #expect(a == Eco(valor: "p2"))
        #expect(b == Eco(valor: "p3"))
        #expect(await transport.calls.count == 2)
    }

    @Test("Pull-to-refresh (.ignorarCache) não entra num GET idêntico em voo: vai à rede")
    func ignorarCacheNaoDeduplica() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)
        var refresh = Endpoint<Eco>.eco(cursor: "p2")
        refresh.cachePolicy = .ignorarCache

        async let normal = client.send(.eco(cursor: "p2"))
        try await transport.waitForPending(1)
        async let atualizado = client.send(refresh)
        try await transport.waitForPending(2)

        let pendentes = await transport.pendingCalls
        #expect(pendentes.map(\.request.cachePolicy) == [.useProtocolCachePolicy, .reloadIgnoringLocalCacheData])
        for call in pendentes { await transport.respond(to: call.id, body: ecoBody("p2")) }
        _ = try await (normal, atualizado)
        #expect(await transport.calls.count == 2)
    }

    @Test("Quem entra num voo herda a prioridade de quem chegou primeiro (documentado no HTTPClient)")
    func dedupHerdaPrioridadeDoPrimeiro() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        async let fundo = client.send(.eco(cursor: "p2", priority: .fundo))
        try await transport.waitForPending(1)
        async let alta = client.send(.eco(cursor: "p2", priority: .alta))
        try await Task.sleep(for: .milliseconds(50))

        let pendentes = await transport.pendingCalls
        #expect(pendentes.map(\.priority) == [.fundo])
        await transport.respond(to: pendentes[0].id, body: ecoBody("p2"))
        _ = try await (fundo, alta)
        #expect(await transport.calls.count == 1)
    }

    @Test("POST nunca é deduplicado")
    func postNaoDeduplica() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        async let a = client.send(.eco(method: .post))
        async let b = client.send(.eco(method: .post))
        try await transport.waitForPending(2)
        for call in await transport.pendingCalls { await transport.respond(to: call.id, body: ecoBody("x")) }
        _ = try await (a, b)

        #expect(await transport.calls.count == 2)
    }

    @Test("Depois de terminar, o mesmo GET vai à rede de novo (dedup é só em voo)")
    func dedupSoEmVoo() async throws {
        let calls = Counter()
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in
            calls.increment()
            return .stub(body: #"{"valor":"ok"}"#)
        })
        _ = try await client.send(.eco())
        _ = try await client.send(.eco())
        #expect(calls.count == 2)
    }

    @Test("Se um de dois interessados cancela, a chamada continua para o outro")
    func cancelarUmInteressadoNaoCancelaAChamada() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        let quemDesiste = Task { try await client.send(.eco()) }
        try await transport.waitForPending(1)
        let quemFica = Task { try await client.send(.eco()) }
        try await Task.sleep(for: .milliseconds(50))

        quemDesiste.cancel()
        await #expect(throws: NetworkError.cancelado) { try await quemDesiste.value }

        let pendente = try #require(await transport.pendingCalls.first)
        await transport.respond(to: pendente.id, body: ecoBody("ok"))
        #expect(try await quemFica.value == Eco(valor: "ok"))
        #expect(await transport.cancelledCallIDs.isEmpty)
    }

    @Test("Quando todos os interessados cancelam, a chamada de verdade é cancelada")
    func cancelarTodosCancelaAChamada() async throws {
        let transport = ControllableTransport()
        let client = HTTPClient(baseURL: baseURL, transport: transport)

        let a = Task { try await client.send(.eco()) }
        try await transport.waitForPending(1)
        let b = Task { try await client.send(.eco()) }
        try await Task.sleep(for: .milliseconds(50))

        a.cancel()
        b.cancel()
        await #expect(throws: NetworkError.cancelado) { try await a.value }
        await #expect(throws: NetworkError.cancelado) { try await b.value }
        try await transport.waitForCancelled(1)
        #expect(await transport.cancelledCallIDs.count == 1)
    }

    // MARK: - Cancelamento até a tarefa HTTP

    @Test("Cancelar a tarefa Swift cancela a URLSessionTask (stopLoading chega ao protocolo)")
    func cancelamentoChegaATarefaHTTP() async throws {
        let stub = StubURLProtocol.Stub { _ in .hang }
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport())

        let task = Task { try await client.send(.eco()) }
        try await stub.waitUntil { $0.requests.count == 1 }
        task.cancel()

        await #expect(throws: NetworkError.cancelado) { try await task.value }
        try await stub.waitUntil { $0.stoppedCount == 1 }
    }

    @Test("Cancelar quem espera vaga tira da fila sem chegar ao transporte")
    func cancelarNaFila() async throws {
        let transport = ControllableTransport()
        let scheduler = RequestScheduler(maxConcurrentPerHost: 1)
        let client = HTTPClient(baseURL: baseURL, transport: transport, scheduler: scheduler)

        let ocupa = Task { try await client.send(.eco("/v1/a")) }
        try await transport.waitForPending(1)
        let espera = Task { try await client.send(.eco("/v1/b")) }
        try await waitUntil { await scheduler.waitingCount(host: baseURL.host()!) == 1 }

        espera.cancel()
        await #expect(throws: NetworkError.cancelado) { try await espera.value }
        #expect(await scheduler.waitingCount(host: baseURL.host()!) == 0)

        let pendente = try #require(await transport.pendingCalls.first)
        await transport.respond(to: pendente.id, body: ecoBody("a"))
        _ = try await ocupa.value
        #expect(await transport.calls.count == 1)
        #expect(await scheduler.runningCount(host: baseURL.host()!) == 0)
    }

    // MARK: - Prioridade e teto por host

    @Test("Com o host lotado, a vaga que abre vai para a maior prioridade (FIFO na mesma)")
    func prioridadeNaFila() async throws {
        let transport = ControllableTransport()
        let scheduler = RequestScheduler(maxConcurrentPerHost: 1)
        let client = HTTPClient(baseURL: baseURL, transport: transport, scheduler: scheduler)
        let host = baseURL.host()!

        let ocupa = Task { try await client.send(.eco("/v1/ocupa", priority: .fundo)) }
        try await transport.waitForPending(1)

        var tarefas: [Task<Eco, any Error>] = []
        for (path, priority) in [("/v1/fundo", RequestPriority.fundo), ("/v1/utilidade-1", .utilidade),
                                 ("/v1/alta", .alta), ("/v1/utilidade-2", .utilidade)] {
            tarefas.append(Task { try await client.send(.eco(path, priority: priority)) })
            let esperado = tarefas.count
            try await waitUntil { await scheduler.waitingCount(host: host) == esperado }
        }

        // Libera uma por vez e anota a ordem em que chegam ao transporte.
        var ordem: [String] = []
        for _ in 0..<5 {
            let call = try #require(await transport.pendingCalls.first)
            ordem.append(call.request.url!.path())
            await transport.respond(to: call.id, body: ecoBody("ok"))
            try await waitUntil {
                let pend = await transport.pendingCalls.count
                let fila = await scheduler.waitingCount(host: host)
                // Sem `emCurso`, a chamada que saiu da fila e ainda não chegou ao transporte pareceria o fim.
                let emCurso = await scheduler.runningCount(host: host)
                return pend == 1 || (pend == 0 && fila == 0 && emCurso == 0)
            }
        }

        #expect(ordem == ["/v1/ocupa", "/v1/alta", "/v1/utilidade-1", "/v1/utilidade-2", "/v1/fundo"])
        _ = try await ocupa.value
        for tarefa in tarefas { _ = try await tarefa.value }
    }

    @Test("O teto vale por host: outro host não espera")
    func tetoPorHost() async throws {
        let transport = ControllableTransport()
        let scheduler = RequestScheduler(maxConcurrentPerHost: 1)
        let clientA = HTTPClient(baseURL: URL(string: "https://a.test")!, transport: transport, scheduler: scheduler)
        let clientB = HTTPClient(baseURL: URL(string: "https://b.test")!, transport: transport, scheduler: scheduler)

        async let a = clientA.send(.eco())
        async let b = clientB.send(.eco())
        try await transport.waitForPending(2)
        #expect(await scheduler.runningCount(host: "a.test") == 1)
        #expect(await scheduler.runningCount(host: "b.test") == 1)

        for call in await transport.pendingCalls { await transport.respond(to: call.id, body: ecoBody("ok")) }
        _ = try await (a, b)
    }

    @Test("Teto de N permite N simultâneas e segura a seguinte")
    func tetoDeConcorrencia() async throws {
        let transport = ControllableTransport()
        let scheduler = RequestScheduler(maxConcurrentPerHost: 3)
        let client = HTTPClient(baseURL: baseURL, transport: transport, scheduler: scheduler)

        let tarefas = (1...4).map { n in Task { try await client.send(.eco("/v1/\(n)")) } }
        try await transport.waitForPending(3)
        try await waitUntil { await scheduler.waitingCount(host: baseURL.host()!) == 1 }
        #expect(await transport.pendingCalls.count == 3)

        while true {
            let pendentes = await transport.pendingCalls
            let naFila = await scheduler.waitingCount(host: baseURL.host()!)
            if pendentes.isEmpty && naFila == 0 { break }
            for call in pendentes { await transport.respond(to: call.id, body: ecoBody("ok")) }
            try await Task.sleep(for: .milliseconds(5))
        }
        for tarefa in tarefas { _ = try await tarefa.value }
        #expect(await transport.calls.count == 4)
    }

    @Test("A prioridade chega à URLSessionTask", arguments: RequestPriority.allCases)
    func prioridadeNaURLSessionTask(priority: RequestPriority) async throws {
        let stub = StubURLProtocol.Stub { _ in .respond(status: 200, body: ecoBody("ok")) }
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport())

        _ = try await client.send(.eco(), priority: priority)

        #expect(stub.priorities == [priority.urlSessionTaskPriority])
    }

    @Test("Mapeamento de prioridade para URLSessionTask")
    func mapeamentoDePrioridade() {
        #expect(RequestPriority.alta.urlSessionTaskPriority == URLSessionTask.highPriority)
        #expect(RequestPriority.utilidade.urlSessionTaskPriority == URLSessionTask.defaultPriority)
        #expect(RequestPriority.fundo.urlSessionTaskPriority == URLSessionTask.lowPriority)
        #expect(RequestPriority.fundo < .utilidade && RequestPriority.utilidade < .alta)
    }
}

/// Espera uma condição assíncrona (com prazo), para sincronizar com a fila sem `sleep` fixo.
func waitUntil(timeout: Duration = .seconds(5), _ condition: @Sendable () async -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while await !condition() {
        guard clock.now < deadline else { throw StubURLProtocol.StubTimeout() }
        try await Task.sleep(for: .milliseconds(2))
    }
}
