import Foundation
import Network
import Synchronization

/// `URLProtocol` de teste. Cada `Stub` atende um host único (`stub-<uuid>.test`), então testes
/// em paralelo não se misturam. Registra requisições, prioridade da `URLSessionTask` e cancelamentos.
public final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    /// O que responder a uma requisição.
    public enum Behavior: Sendable {
        case respond(status: Int, body: Data = Data(), headers: [String: String] = [:])
        case fail(URLError.Code)
        /// Não responde nunca: serve para provar que o cancelamento chega à tarefa HTTP.
        case hang
        /// Redireciona para `location` (mantém os cabeçalhos da requisição, como um servidor faria).
        case redirect(to: URL, status: Int = 302)
        /// Pede ao cliente um desafio de confiança do servidor (sem `SecTrust`) e, se aceito ou tratado
        /// pelo padrão, responde `status`. Recusado (`cancel`), falha com `URLError.cancelled`,
        /// que é o que o `URLSession` entrega quando o delegate cancela o desafio num TLS real.
        case serverTrustChallenge(thenStatus: Int)
    }

    /// Um servidor falso para um teste.
    public final class Stub: Sendable {
        public let host: String
        private let handler: @Sendable (URLRequest) -> Behavior
        private let state = Mutex(Log())

        struct Log {
            var requests: [URLRequest] = []
            var priorities: [Float] = []
            var stopped = 0
        }

        public init(handler: @escaping @Sendable (URLRequest) -> Behavior) {
            host = "stub-\(UUID().uuidString.lowercased()).test"
            self.handler = handler
            StubURLProtocol.register(self)   // atende já (ex.: destino de um redirect de outro stub)
        }

        public var baseURL: URL { URL(string: "https://\(host)")! }
        public var requests: [URLRequest] { state.withLock { $0.requests } }
        /// `URLSessionTask.priority` de cada requisição recebida.
        public var priorities: [Float] { state.withLock { $0.priorities } }
        /// Quantas cargas foram interrompidas por `stopLoading` (cancelamento da tarefa HTTP).
        public var stoppedCount: Int { state.withLock { $0.stopped } }

        func record(_ request: URLRequest, priority: Float?) -> Behavior {
            state.withLock {
                $0.requests.append(request)
                if let priority { $0.priorities.append(priority) }
            }
            return handler(request)
        }

        func recordStop() {
            state.withLock { $0.stopped += 1 }
        }

        /// Espera até `condition` valer (ou estoura o prazo).
        public func waitUntil(timeout: Duration = .seconds(5), _ condition: @Sendable (Stub) -> Bool) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: timeout)
            while !condition(self) {
                guard clock.now < deadline else { throw StubTimeout() }
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        /// Transporte real (`URLSessionTransport`) que fala com este stub.
        public func makeTransport(security: TransportSecurity = .default) -> URLSessionTransport {
            StubURLProtocol.register(self)
            return URLSessionTransport(security: security) { configuration in
                configuration.protocolClasses = [StubURLProtocol.self]
            }
        }
    }

    public struct StubTimeout: Error { public init() {} }

    private static let registry = Mutex<[String: Stub]>([:])

    static func register(_ stub: Stub) {
        registry.withLock { $0[stub.host] = stub }
    }

    private static func stub(for request: URLRequest) -> Stub? {
        guard let host = request.url?.host() else { return nil }
        return registry.withLock { $0[host] }
    }

    // MARK: - URLProtocol

    override public class func canInit(with request: URLRequest) -> Bool { stub(for: request) != nil }
    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public func startLoading() {
        guard let stub = Self.stub(for: request), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        switch stub.record(request, priority: task?.priority) {
        case .respond(let status, let body, let headers):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .fail(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .hang:
            break
        case .redirect(let location, let status):
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Location": location.absoluteString]
            )!
            var redirected = request
            redirected.url = location
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
        case .serverTrustChallenge(let status):
            pendingStatus.withLock { $0 = status }
            let space = URLProtectionSpace(
                host: url.host() ?? "", port: url.port ?? 443, protocol: url.scheme,
                realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust
            )
            let challenge = URLAuthenticationChallenge(
                protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
                failureResponse: nil, error: nil, sender: self
            )
            client?.urlProtocol(self, didReceive: challenge)
        }
    }

    // MARK: - Desafio (`.serverTrustChallenge`)

    private let pendingStatus = Mutex<Int?>(nil)

    private func finishChallenge(accepted: Bool) {
        guard let status = pendingStatus.withLock({ value -> Int? in defer { value = nil }; return value }),
              let url = request.url else { return }
        guard accepted else {
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override public func stopLoading() {
        Self.stub(for: request)?.recordStop()
    }
}

extension StubURLProtocol: URLAuthenticationChallengeSender {
    public func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) { finishChallenge(accepted: true) }
    public func continueWithoutCredential(for challenge: URLAuthenticationChallenge) { finishChallenge(accepted: true) }
    public func cancel(_ challenge: URLAuthenticationChallenge) { finishChallenge(accepted: false) }
    public func performDefaultHandling(for challenge: URLAuthenticationChallenge) { finishChallenge(accepted: true) }
    public func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) { finishChallenge(accepted: true) }
}
