import Foundation
import os
import Security
import Synchronization

/// Decide a resposta a um desafio de autenticação do `URLSession` segundo a `TransportSecurity`.
///
/// Separado do delegate para ser testável sem servidor: recebe o método, o `SecTrust` e o host.
public struct TransportSecurityEvaluator: Sendable {
    public let security: TransportSecurity
    private let identityProvider: any ClientIdentityProvider
    private let logger = Logger(subsystem: "dev.monitorcidadao.app", category: "TransportSecurity")

    public init(security: TransportSecurity, identityProvider: any ClientIdentityProvider = KeychainClientIdentityProvider()) {
        self.security = security
        self.identityProvider = identityProvider
    }

    public func evaluate(
        authenticationMethod: String,
        serverTrust: SecTrust?,
        host: String
    ) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        switch authenticationMethod {
        case NSURLAuthenticationMethodServerTrust:
            guard let hashes = security.pinning.pins(forHost: host) else { return (.performDefaultHandling, nil) }
            guard let serverTrust, PinValidator.validate(serverTrust, host: host, pinnedHashes: hashes) else {
                logger.error("pinning recusou \(host, privacy: .public)")
                return (.cancelAuthenticationChallenge, nil)
            }
            return (.useCredential, URLCredential(trust: serverTrust))

        case NSURLAuthenticationMethodClientCertificate:
            guard case .pkcs12(let label) = security.clientIdentity else { return (.performDefaultHandling, nil) }
            guard let credential = identityProvider.credential(forKeychainLabel: label) else {
                logger.error("mTLS ligado, mas a identidade '\(label, privacy: .public)' não está no Keychain")
                return (.performDefaultHandling, nil)
            }
            return (.useCredential, credential)

        default:
            return (.performDefaultHandling, nil)
        }
    }
}

/// Validação de pinning SPKI: a cadeia precisa ser confiável **e** conter uma chave pinada.
public enum PinValidator {
    public static func validate(_ trust: SecTrust, host: String, pinnedHashes: Set<String>) -> Bool {
        guard !pinnedHashes.isEmpty else { return false }
        SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString))
        guard SecTrustEvaluateWithError(trust, nil) else { return false }
        let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
        return chain.contains { certificate in
            SPKIHash.sha256Base64(of: certificate).map(pinnedHashes.contains) ?? false
        }
    }
}

/// Delegate do `URLSession`: aplica a `TransportSecurity` aos desafios e a política de redirect.
///
/// Os desafios são tratados no nível da **tarefa** (sem o método de nível de sessão, o `URLSession`
/// entrega a confiança do servidor e o certificado de cliente aqui), para saber qual tarefa o pinning recusou:
/// recusar o desafio faz o `URLSession` terminar a tarefa com `URLError.cancelled`, e o transporte usa a
/// marca para devolver `.serverCertificateUntrusted` (→ `NetworkError.segurancaTransporte`) em vez de `.cancelado`.
final class SessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    let evaluator: TransportSecurityEvaluator
    private let refusedTasks = Mutex<Set<Int>>([])

    init(evaluator: TransportSecurityEvaluator) {
        self.evaluator = evaluator
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        let (disposition, credential) = evaluator.evaluate(
            authenticationMethod: space.authenticationMethod,
            serverTrust: space.serverTrust,
            host: space.host
        )
        if disposition == .cancelAuthenticationChallenge {
            let id = task.taskIdentifier
            refusedTasks.withLock { _ = $0.insert(id) }
        }
        completionHandler(disposition, credential)
    }

    /// `true` se a segurança de transporte recusou a tarefa (consome a marca).
    func takeSecurityRefusal(taskIdentifier: Int) -> Bool {
        refusedTasks.withLock { $0.remove(taskIdentifier) != nil }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(RedirectPolicy.request(for: request, redirectedFrom: response.url))
    }
}

/// Política de redirect: o `Authorization` nunca segue para outra origem (scheme, host ou porta).
///
/// O `URLSession` hoje já descarta o cabeçalho quando o host muda, mas isso não é documentado;
/// aqui a regra é explícita e testada.
public enum RedirectPolicy {
    public static func request(for request: URLRequest, redirectedFrom origin: URL?) -> URLRequest {
        guard let origin, let destination = request.url, !sameOrigin(origin, destination) else { return request }
        var sanitized = request
        sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
        return sanitized
    }

    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        a.scheme?.lowercased() == b.scheme?.lowercased()
            && a.host()?.lowercased() == b.host()?.lowercased()
            && effectivePort(a) == effectivePort(b)
    }

    private static func effectivePort(_ url: URL) -> Int? {
        url.port ?? (url.scheme?.lowercased() == "https" ? 443 : url.scheme?.lowercased() == "http" ? 80 : nil)
    }
}
