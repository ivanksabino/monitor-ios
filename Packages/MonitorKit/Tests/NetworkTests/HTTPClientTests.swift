import Foundation
@testable import Network
import Testing
import TestSupport

@Suite("HTTPClient: montagem, decodificação e erros tipados")
struct HTTPClientTests {
    private struct Pagina: Decodable, Sendable, Equatable {
        let itens: [Item]
        let proximoCursor: String?

        struct Item: Decodable, Sendable, Equatable {
            let id: String
            let publicadoEm: Date
            let temExplicacao: Bool
        }
    }

    @Test("Decodifica snake_case e data ISO 8601 com fuso")
    func decodificaContrato() async throws {
        let body = #"{"itens":[{"id":"post-1","publicado_em":"2027-03-12T10:00:00-03:00","tem_explicacao":true}],"proximo_cursor":null}"#
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in .stub(body: body) })

        let pagina = try await client.send(Endpoint<Pagina>(path: "/v1/pessoas/x/posts"))

        #expect(pagina.proximoCursor == nil)
        #expect(pagina.itens.first?.id == "post-1")
        #expect(pagina.itens.first?.publicadoEm == Date(timeIntervalSince1970: 1_804_856_400))
    }

    @Test("Monta URL com caminho, query (sem nil), método, corpo e Content-Type")
    func montaRequisicao() throws {
        let endpoint = Endpoint<EmptyResponse>(
            path: "/v1/pessoas/cam-1001/posts",
            method: .post,
            query: [URLQueryItem(name: "cursor", value: "p2"), URLQueryItem(name: "vazio", value: nil)],
            headers: ["X-Teste": "1"],
            body: Data("{}".utf8),
            cachePolicy: .ignorarCache,
            timeout: 5
        )
        let request = try endpoint.makeRequest(baseURL: baseURL)

        #expect(request.url?.absoluteString == "https://api.monitorcidadao.test/v1/pessoas/cam-1001/posts?cursor=p2")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Teste") == "1")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.timeoutInterval == 5)
    }

    @Test("204 decodifica como EmptyResponse")
    func semConteudo() async throws {
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in .stub(204, body: "") })
        let resposta = try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo/cam-1001", method: .post))
        #expect(resposta == EmptyResponse())
    }

    @Test("Erro HTTP decodifica o corpo do contrato")
    func decodificaCorpoDeErro() async throws {
        let body = #"{"erro":{"codigo":"pessoa_nao_encontrada","mensagem":"Pessoa não encontrada"}}"#
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in .stub(404, body: body) })

        await #expect(throws: NetworkError.http(HTTPFailure(
            status: 404,
            erro: APIErrorBody(codigo: "pessoa_nao_encontrada", mensagem: "Pessoa não encontrada")
        ))) {
            try await client.send(.eco())
        }
    }

    @Test("Erro HTTP com corpo fora do contrato fica sem APIErrorBody")
    func corpoDeErroInvalido() async throws {
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in .stub(500, body: "<html>") })
        await #expect(throws: NetworkError.http(HTTPFailure(status: 500))) { try await client.send(.eco(method: .post)) }
    }

    @Test("429 leva o Retry-After no erro (quando não repete)")
    func retryAfterNoErro() async throws {
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in
            .stub(429, body: #"{"erro":{"codigo":"limite","mensagem":"Calma"}}"#, headers: ["Retry-After": "30"])
        })
        await #expect(throws: NetworkError.http(HTTPFailure(
            status: 429, erro: APIErrorBody(codigo: "limite", mensagem: "Calma"), retryAfter: 30
        ))) {
            try await client.send(.eco(method: .post))
        }
    }

    @Test("Corpo que não bate com o tipo vira .decodificacao")
    func falhaDeDecodificacao() async throws {
        let client = HTTPClient(baseURL: baseURL, transport: ClosureTransport { _, _ in .stub(body: #"{"outro":1}"#) })
        do {
            _ = try await client.send(.eco())
            Issue.record("deveria falhar")
        } catch {
            guard case .decodificacao = error else { Issue.record("esperava .decodificacao, veio \(error)"); return }
        }
    }

    @Test("URLError vira o caso tipado certo", arguments: [
        (URLError.Code.notConnectedToInternet, NetworkError.semRede),
        (.networkConnectionLost, .semRede),
        (.timedOut, .timeout),
        (.cancelled, .cancelado),
        (.serverCertificateUntrusted, .segurancaTransporte),
    ])
    func mapeiaURLError(code: URLError.Code, esperado: NetworkError) async throws {
        let stub = StubURLProtocol.Stub { _ in .fail(code) }
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport())
        await #expect(throws: esperado) { try await client.send(.eco(method: .post)) }
    }

    @Test("Chave de dedup inclui método, URL completa e cabeçalhos")
    func chaveDeDedup() throws {
        let p2 = try Endpoint<Eco>.eco(cursor: "p2").makeRequest(baseURL: baseURL)
        let p3 = try Endpoint<Eco>.eco(cursor: "p3").makeRequest(baseURL: baseURL)
        var comHeader = p2
        comHeader.setValue("x", forHTTPHeaderField: "X-Variante")

        #expect(HTTPClient.dedupKey(for: p2) == HTTPClient.dedupKey(for: p2))
        #expect(HTTPClient.dedupKey(for: p2) != HTTPClient.dedupKey(for: p3))
        #expect(HTTPClient.dedupKey(for: p2) != HTTPClient.dedupKey(for: comHeader))
    }

    @Test("Interceptadores rodam na ordem declarada")
    func ordemDosInterceptadores() async throws {
        struct Marca: Interceptor {
            let nome: String
            func intercept(_ request: URLRequest, context: RequestContext, next: InterceptorNext) async throws -> HTTPResponse {
                var request = request
                let atual = request.value(forHTTPHeaderField: "X-Ordem").map { $0 + "," } ?? ""
                request.setValue(atual + nome, forHTTPHeaderField: "X-Ordem")
                return try await next(request, context)
            }
        }
        let client = HTTPClient(
            baseURL: baseURL,
            transport: ClosureTransport { request, _ in
                .stub(body: #"{"valor":"\#(request.value(forHTTPHeaderField: "X-Ordem") ?? "")"}"#)
            },
            interceptors: [Marca(nome: "a"), Marca(nome: "b"), Marca(nome: "c")]
        )
        #expect(try await client.send(.eco()) == Eco(valor: "a,b,c"))
    }

    @Test("HeadersInterceptor põe os padrões sem sobrescrever os do endpoint")
    func cabecalhosPadrao() async throws {
        let client = HTTPClient(
            baseURL: baseURL,
            transport: ClosureTransport { request, _ in
                let lang = request.value(forHTTPHeaderField: "Accept-Language") ?? ""
                let versao = request.value(forHTTPHeaderField: "X-App-Version") ?? ""
                return .stub(body: #"{"valor":"\#(lang)|\#(versao)"}"#)
            },
            interceptors: [HeadersInterceptor.padrao(appVersion: "1.0 (7)")]
        )
        #expect(try await client.send(.eco()) == Eco(valor: "pt-BR|1.0 (7)"))

        var endpoint = Endpoint<Eco>.eco()
        endpoint.headers["Accept-Language"] = "en"
        #expect(try await client.send(endpoint) == Eco(valor: "en|1.0 (7)"))
    }

    @Test("Log mostra só host e caminho (query pode ter dado do usuário)")
    func logSemQuery() {
        let url = URL(string: "https://api.monitorcidadao.test/v1/busca?q=nome")
        #expect(LoggingInterceptor.redacted(url) == "api.monitorcidadao.test/v1/busca")
    }
}
