import Foundation
@testable import Network
import Synchronization
import Testing
import TestSupport

@Suite("Token: Authorization e renovação single-flight")
struct AuthInterceptorTests {
    final class MemoryTokenStore: TokenStore {
        private let token: Mutex<AuthToken?>
        init(_ token: AuthToken?) { self.token = Mutex(token) }
        func currentToken() async -> AuthToken? { token.withLock { $0 } }
        func save(_ token: AuthToken?) async { self.token.withLock { $0 = token } }
    }

    /// Renovador lento que conta quantas vezes foi chamado.
    final class SlowRefreshing: TokenRefreshing {
        let calls = Counter()
        let fails: Bool
        init(fails: Bool = false) { self.fails = fails }

        func refreshToken(expired: AuthToken) async throws -> AuthToken {
            let n = calls.increment()
            try await Task.sleep(for: .milliseconds(80))
            if fails { throw URLError(.userAuthenticationRequired) }
            return AuthToken("novo-\(n)")
        }
    }

    /// Servidor que só aceita o token "novo-1".
    private func transport() -> ClosureTransport {
        ClosureTransport { request, _ in
            let auth = request.value(forHTTPHeaderField: "Authorization")
            return auth == "Bearer novo-1" ? .stub(body: #"{"valor":"ok"}"#) : .stub(401)
        }
    }

    @Test("Sem sessão (MVP), nenhuma chamada leva Authorization")
    func anonimoSemCabecalho() async throws {
        let client = HTTPClient(
            baseURL: baseURL,
            transport: ClosureTransport { request, _ in
                .stub(body: #"{"valor":"\#(request.value(forHTTPHeaderField: "Authorization") ?? "nenhum")"}"#)
            },
            interceptors: [AuthInterceptor(store: AnonymousTokenStore())]
        )
        #expect(try await client.send(.eco()) == Eco(valor: "nenhum"))
    }

    @Test("Vários 401 simultâneos disparam uma única renovação e todos repetem com o token novo")
    func renovacaoSingleFlight() async throws {
        let store = MemoryTokenStore(AuthToken("vencido"))
        let refreshing = SlowRefreshing()
        let auth = AuthInterceptor(store: store, refresher: TokenRefresher(store: store, refreshing: refreshing))
        let client = HTTPClient(baseURL: baseURL, transport: transport(), interceptors: [auth])

        let resultados = try await withThrowingTaskGroup(of: Eco.self) { group in
            for n in 0..<6 { group.addTask { try await client.send(.eco("/v1/\(n)", method: .post)) } }
            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(resultados.count == 6)
        #expect(resultados.allSatisfy { $0 == Eco(valor: "ok") })
        #expect(refreshing.calls.count == 1)
        #expect(await store.currentToken() == AuthToken("novo-1"))
    }

    @Test("Se outra chamada já renovou, reaproveita o token guardado sem ir à rede")
    func reaproveitaTokenJaRenovado() async throws {
        let store = MemoryTokenStore(AuthToken("novo-1"))
        let refreshing = SlowRefreshing()
        let refresher = TokenRefresher(store: store, refreshing: refreshing)

        let token = try await refresher.validToken(replacing: AuthToken("vencido"))

        #expect(token == AuthToken("novo-1"))
        #expect(refreshing.calls.count == 0)
    }

    @Test("Renovação que falha devolve o 401 original e limpa o token")
    func renovacaoFalha() async throws {
        let store = MemoryTokenStore(AuthToken("vencido"))
        let auth = AuthInterceptor(store: store, refresher: TokenRefresher(store: store, refreshing: SlowRefreshing(fails: true)))
        let client = HTTPClient(baseURL: baseURL, transport: transport(), interceptors: [auth])

        await #expect(throws: NetworkError.http(HTTPFailure(status: 401))) { try await client.send(.eco()) }
        #expect(await store.currentToken() == nil)
    }
}
