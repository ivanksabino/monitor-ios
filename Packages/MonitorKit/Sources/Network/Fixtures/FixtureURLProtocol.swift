#if DEBUG
import Foundation
import Synchronization

/// Resposta servida pelas fixtures.
public struct FixtureResponse: Sendable, Equatable {
    public var status: Int
    public var body: Data?
    public var headers: [String: String]

    public init(status: Int, body: Data? = nil, headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }

    public static func json(_ data: Data, status: Int = 200) -> FixtureResponse {
        FixtureResponse(status: status, body: data, headers: ["Content-Type": "application/json"])
    }

    public static let noContent = FixtureResponse(status: 204)

    /// Erro no formato do contrato (`{ "erro": { "codigo", "mensagem" } }`).
    public static func erro(status: Int, codigo: String, mensagem: String, headers: [String: String] = [:]) -> FixtureResponse {
        let body = #"{"erro":{"codigo":"\#(codigo)","mensagem":"\#(mensagem)"}}"#
        return FixtureResponse(
            status: status,
            body: Data(body.utf8),
            headers: headers.merging(["Content-Type": "application/json"]) { current, _ in current }
        )
    }
}

/// Pasta com os JSON do contrato (`contracts/fixtures`).
/// No app, o script de build copia a pasta para `Fixtures/` dentro do bundle, só na configuração Debug.
public struct FixtureStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Fixtures copiadas para o bundle do app.
    public static func bundled(in bundle: Bundle = .main, subdirectory: String = "Fixtures") -> FixtureStore? {
        guard let url = bundle.resourceURL?.appending(path: subdirectory, directoryHint: .isDirectory),
              FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        else { return nil }
        return FixtureStore(directory: url)
    }

    public func data(named name: String) -> Data? {
        try? Data(contentsOf: directory.appending(path: name))
    }
}

/// Mapeia uma requisição para a fixture correspondente (a tabela de rotas fica no `APIClient`).
public protocol FixtureResolver: Sendable {
    func response(for request: URLRequest, store: FixtureStore) -> FixtureResponse?
}

/// Configuração do transporte de fixtures de **uma** sessão.
public struct FixtureConfiguration: Sendable {
    public var resolver: any FixtureResolver
    public var store: FixtureStore
    /// Latência artificial sorteada a cada chamada (padrão do contrato: 400–900 ms).
    public var latency: ClosedRange<TimeInterval>
    /// Modo falha global: toda chamada responde `failureStatus`. Por chamada, use `?fail=1`.
    public var failAll: Bool
    public var failureStatus: Int
    /// Hosts atendidos. `nil` = qualquer host.
    public var hosts: Set<String>?

    public init(
        resolver: any FixtureResolver,
        store: FixtureStore,
        latency: ClosedRange<TimeInterval> = 0.4...0.9,
        failAll: Bool = false,
        failureStatus: Int = 503,
        hosts: Set<String>? = nil
    ) {
        self.resolver = resolver
        self.store = store
        self.latency = latency
        self.failAll = failAll
        self.failureStatus = failureStatus
        self.hosts = hosts
    }
}

/// Fixtures ligadas numa sessão: handle para mudar a configuração (menu de debug) ou desligar.
public struct FixtureSession: Sendable, Hashable {
    public let key: String

    /// Altera a configuração desta sessão (ex.: ligar o modo falha).
    public func update(_ change: (inout FixtureConfiguration) -> Void) {
        FixtureURLProtocol.update(key: key, change)
    }

    /// Desliga as fixtures desta sessão (as requisições passam a ir à rede).
    public func unregister() {
        FixtureURLProtocol.unregister(key: key)
    }

    public var configuration: FixtureConfiguration? { FixtureURLProtocol.configuration(key: key) }
}

/// `URLProtocol` que responde com as fixtures do contrato **dentro da pilha de rede real**
/// (a requisição passa por interceptadores, fila, retry e decodificação como em produção).
///
/// A configuração é **por sessão**: `register(_:in:)` guarda a configuração num registro por chave e grava
/// a chave num cabeçalho da sessão (`httpAdditionalHeaders`); o protocolo só atende requisições que trazem
/// uma chave registrada. Assim duas sessões (dois `AppContainer`, testes em paralelo) não se contaminam.
/// O cabeçalho só existe em Debug e só em sessões com fixtures.
///
/// Existe só em Debug.
public final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    /// Cabeçalho que liga a requisição à configuração da sua sessão.
    public static let sessionHeader = "X-Monitor-Fixtures"

    private static let registry = Mutex<[String: FixtureConfiguration]>([:])

    /// Liga as fixtures com `configuration` na sessão que vai usar `sessionConfiguration`.
    @discardableResult
    public static func register(
        _ configuration: FixtureConfiguration,
        in sessionConfiguration: URLSessionConfiguration
    ) -> FixtureSession {
        let key = UUID().uuidString
        registry.withLock { $0[key] = configuration }
        var headers = sessionConfiguration.httpAdditionalHeaders ?? [:]
        headers[sessionHeader] = key
        sessionConfiguration.httpAdditionalHeaders = headers
        sessionConfiguration.protocolClasses = [FixtureURLProtocol.self] + (sessionConfiguration.protocolClasses ?? [])
        return FixtureSession(key: key)
    }

    static func update(key: String, _ change: (inout FixtureConfiguration) -> Void) {
        registry.withLock { registry in
            guard var value = registry[key] else { return }
            change(&value)
            registry[key] = value
        }
    }

    static func unregister(key: String) {
        registry.withLock { $0[key] = nil }
    }

    static func configuration(key: String) -> FixtureConfiguration? {
        registry.withLock { $0[key] }
    }

    static func configuration(for request: URLRequest) -> FixtureConfiguration? {
        request.value(forHTTPHeaderField: sessionHeader).flatMap(configuration(key:))
    }

    // MARK: - URLProtocol

    private let cancelled = Mutex(false)

    override public class func canInit(with request: URLRequest) -> Bool {
        guard let configuration = configuration(for: request), let host = request.url?.host() else { return false }
        return configuration.hosts?.contains(host) ?? true
    }

    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public func startLoading() {
        guard let configuration = Self.configuration(for: request), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let fixture = Self.response(for: request, configuration: configuration)
        let delay = TimeInterval.random(in: configuration.latency)
        let runLoop = RunLoopRef(CFRunLoopGetCurrent())

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [self] in
            runLoop.perform { [self] in
                guard !cancelled.withLock({ $0 }) else { return }
                deliver(fixture, url: url)
            }
        }
    }

    override public func stopLoading() {
        cancelled.withLock { $0 = true }
    }

    private func deliver(_ fixture: FixtureResponse, url: URL) {
        guard let response = HTTPURLResponse(url: url, statusCode: fixture.status, httpVersion: "HTTP/1.1", headerFields: fixture.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let body = fixture.body { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Resposta para a requisição: modo falha → rota do resolver → 404 do contrato.
    static func response(for request: URLRequest, configuration: FixtureConfiguration) -> FixtureResponse {
        let failRequested = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
            .queryItems?.contains { $0.name == "fail" && $0.value == "1" } ?? false
        if configuration.failAll || failRequested {
            return .erro(status: configuration.failureStatus, codigo: "falha_simulada", mensagem: "Falha simulada pelas fixtures")
        }
        return configuration.resolver.response(for: request, store: configuration.store)
            ?? .erro(status: 404, codigo: "nao_encontrado", mensagem: "Sem fixture para \(request.url?.path() ?? "?")")
    }

    /// Entrega o bloco no run loop da thread que chamou `startLoading`, como o `URLProtocolClient` espera.
    private struct RunLoopRef: @unchecked Sendable {
        let runLoop: CFRunLoop

        init(_ runLoop: CFRunLoop) { self.runLoop = runLoop }

        func perform(_ block: @escaping @Sendable () -> Void) {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, block)
            CFRunLoopWakeUp(runLoop)
        }
    }
}
#endif
