import Foundation

/// Token de acesso enviado como `Authorization: Bearer`.
public struct AuthToken: Sendable, Hashable {
    public let value: String

    public init(_ value: String) {
        self.value = value
    }
}

/// Onde o token atual vive (no app: Keychain, via `Storage`).
public protocol TokenStore: Sendable {
    func currentToken() async -> AuthToken?
    func save(_ token: AuthToken?) async
}

/// Quem sabe trocar um token vencido por um novo (ainda não há login: é só a interface).
public protocol TokenRefreshing: Sendable {
    func refreshToken(expired: AuthToken) async throws -> AuthToken
}

/// Loja sem sessão: o MVP não tem login, então nenhuma chamada leva `Authorization`.
public struct AnonymousTokenStore: TokenStore {
    public init() {}
    public func currentToken() async -> AuthToken? { nil }
    public func save(_ token: AuthToken?) async {}
}

/// Renovação de token *single-flight*: várias chamadas que recebem 401 ao mesmo tempo
/// disparam uma única renovação e todas esperam o mesmo resultado.
public actor TokenRefresher {
    private let store: any TokenStore
    private let refreshing: any TokenRefreshing
    private var inFlight: Task<AuthToken, any Error>?

    public init(store: any TokenStore, refreshing: any TokenRefreshing) {
        self.store = store
        self.refreshing = refreshing
    }

    /// Devolve um token válido no lugar de `expired`.
    /// Se outra chamada já renovou (o token guardado é outro), reaproveita sem ir à rede.
    public func validToken(replacing expired: AuthToken) async throws -> AuthToken {
        if let inFlight { return try await inFlight.value }

        let task = Task { [store, refreshing] in
            if let current = await store.currentToken(), current != expired { return current }
            do {
                let renewed = try await refreshing.refreshToken(expired: expired)
                await store.save(renewed)
                return renewed
            } catch {
                await store.save(nil)
                throw error
            }
        }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }
}

/// Põe o token na requisição e, num 401, renova uma vez (single-flight) e repete a chamada.
/// Repetir depois de 401 é seguro mesmo em método não idempotente: o servidor não processou o pedido.
public struct AuthInterceptor: Interceptor {
    private let store: any TokenStore
    private let refresher: TokenRefresher?

    public init(store: any TokenStore, refresher: TokenRefresher? = nil) {
        self.store = store
        self.refresher = refresher
    }

    public func intercept(
        _ request: URLRequest,
        context: RequestContext,
        next: InterceptorNext
    ) async throws -> HTTPResponse {
        let token = await store.currentToken()
        let response = try await next(Self.authorized(request, with: token), context)

        guard response.status == 401, let token, let refresher else { return response }
        let renewed: AuthToken
        do {
            renewed = try await refresher.validToken(replacing: token)
        } catch is CancellationError {
            throw NetworkError.cancelado
        } catch {
            return response
        }
        return try await next(Self.authorized(request, with: renewed), context)
    }

    private static func authorized(_ request: URLRequest, with token: AuthToken?) -> URLRequest {
        guard let token else { return request }
        var request = request
        request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
        return request
    }
}
