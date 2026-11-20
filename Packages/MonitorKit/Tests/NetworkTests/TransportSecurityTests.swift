import Foundation
@testable import Network
import Security
import Testing
import TestSupport

/// Certificados de teste gerados por `scripts/gerar-certificados-teste.sh` (CA própria, host `.test`).
enum CertificadosDeTeste {
    struct Manifesto: Decodable {
        let host: String
        let senhaP12: String
        let verificarEmEpoch: TimeInterval
        let spkiSha256: [String: String]
    }

    static let pasta = Bundle.module.resourceURL!.appending(path: "Certificados")

    static let manifesto: Manifesto = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try! decoder.decode(Manifesto.self, from: Data(contentsOf: pasta.appending(path: "certificados.json")))
    }()

    static func certificado(_ nome: String) -> SecCertificate {
        let der = try! Data(contentsOf: pasta.appending(path: "\(nome).der"))
        return SecCertificateCreateWithData(nil, der as CFData)!
    }

    static func pkcs12() -> Data {
        try! Data(contentsOf: pasta.appending(path: "cliente.p12"))
    }

    static func hash(_ nome: String) -> String { manifesto.spkiSha256[nome]! }

    /// `SecTrust` do servidor de teste: folha + CA, ancorado só na CA de teste, numa data fixa.
    static func trust(folha: String, ancorarNaCA: Bool = true) -> SecTrust {
        var criado: SecTrust?
        let cadeia = [certificado(folha), certificado("ca")] as CFArray
        SecTrustCreateWithCertificates(cadeia, SecPolicyCreateSSL(true, manifesto.host as CFString), &criado)
        let trust = criado!
        if ancorarNaCA {
            SecTrustSetAnchorCertificates(trust, [certificado("ca")] as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, true)
        }
        SecTrustSetVerifyDate(trust, Date(timeIntervalSince1970: manifesto.verificarEmEpoch) as CFDate)
        return trust
    }
}

@Suite("TransportSecurity: pinning SPKI e mTLS prontos e desligados")
struct TransportSecurityTests {
    private let host = CertificadosDeTeste.manifesto.host

    // MARK: - Desligado por padrão

    @Test("O padrão do MVP é sem pinning e sem mTLS")
    func padraoDesligado() {
        #expect(TransportSecurity.default == TransportSecurity(pinning: .none, clientIdentity: .none))
        #expect(TransportSecurity.default.isEnabled == false)
        #expect(TransportSecurity().isEnabled == false)
    }

    @Test("URLSessionTransport sem argumentos usa a segurança padrão (desligada)")
    func transportePadrao() throws {
        let transport = URLSessionTransport()
        let delegate = try #require(transport.session.delegate as? SessionDelegate)
        #expect(delegate.evaluator.security == .default)
    }

    @Test("Desligado: qualquer desafio segue o tratamento padrão do sistema")
    func desligadoNaoInterfere() {
        let evaluator = TransportSecurityEvaluator(security: .default, identityProvider: IdentidadeFixa(nil))
        let trust = CertificadosDeTeste.trust(folha: "servidor-rsa")
        for method in [NSURLAuthenticationMethodServerTrust, NSURLAuthenticationMethodClientCertificate, NSURLAuthenticationMethodHTTPBasic] {
            let (disposition, credential) = evaluator.evaluate(authenticationMethod: method, serverTrust: trust, host: host)
            #expect(disposition == .performDefaultHandling)
            #expect(credential == nil)
        }
    }

    // MARK: - SPKI

    @Test("Hash SPKI bate com o do openssl", arguments: ["servidor-rsa", "servidor-ec", "ca", "cliente"])
    func hashSPKIBateComOpenSSL(nome: String) {
        let calculado = SPKIHash.sha256Base64(of: CertificadosDeTeste.certificado(nome))
        #expect(calculado == CertificadosDeTeste.hash(nome))
    }

    @Test("Comprimento DER de forma curta e longa")
    func comprimentoDER() {
        #expect(SPKIHash.DER.length(0x7F) == Data([0x7F]))
        #expect(SPKIHash.DER.length(0x80) == Data([0x81, 0x80]))
        #expect(SPKIHash.DER.length(0x010F) == Data([0x82, 0x01, 0x0F]))
    }

    // MARK: - Pinning

    @Test("Cadeia confiável com a chave da folha pinada passa", arguments: ["servidor-rsa", "servidor-ec"])
    func pinDaFolha(folha: String) {
        let trust = CertificadosDeTeste.trust(folha: folha)
        #expect(PinValidator.validate(trust, host: host, pinnedHashes: [CertificadosDeTeste.hash(folha)]))
    }

    @Test("Pinar a CA (chave intermediária/raiz) também passa")
    func pinDaCA() {
        let trust = CertificadosDeTeste.trust(folha: "servidor-rsa")
        #expect(PinValidator.validate(trust, host: host, pinnedHashes: [CertificadosDeTeste.hash("ca")]))
    }

    @Test("Chave fora da lista é recusada mesmo com cadeia confiável")
    func pinErrado() {
        let trust = CertificadosDeTeste.trust(folha: "servidor-rsa")
        #expect(!PinValidator.validate(trust, host: host, pinnedHashes: [CertificadosDeTeste.hash("servidor-ec")]))
        #expect(!PinValidator.validate(trust, host: host, pinnedHashes: []))
    }

    @Test("Pin certo não salva cadeia não confiável")
    func cadeiaNaoConfiavel() {
        let trust = CertificadosDeTeste.trust(folha: "servidor-rsa", ancorarNaCA: false)
        #expect(!PinValidator.validate(trust, host: host, pinnedHashes: [CertificadosDeTeste.hash("servidor-rsa")]))
    }

    @Test("Host diferente do certificado é recusado")
    func hostErrado() {
        let trust = CertificadosDeTeste.trust(folha: "servidor-rsa")
        #expect(!PinValidator.validate(trust, host: "outro.test", pinnedHashes: [CertificadosDeTeste.hash("servidor-rsa")]))
    }

    @Test("Avaliador com pinning ligado aceita o pin e cancela o resto")
    func avaliadorComPinning() {
        let security = TransportSecurity(pinning: .spki(pinsPorHost: [host: [CertificadosDeTeste.hash("servidor-rsa")]]))
        let evaluator = TransportSecurityEvaluator(security: security, identityProvider: IdentidadeFixa(nil))

        let ok = evaluator.evaluate(
            authenticationMethod: NSURLAuthenticationMethodServerTrust,
            serverTrust: CertificadosDeTeste.trust(folha: "servidor-rsa"),
            host: host
        )
        #expect(ok.0 == .useCredential)
        #expect(ok.1 != nil)

        let recusado = evaluator.evaluate(
            authenticationMethod: NSURLAuthenticationMethodServerTrust,
            serverTrust: CertificadosDeTeste.trust(folha: "servidor-ec"),
            host: host
        )
        #expect(recusado.0 == .cancelAuthenticationChallenge)

        let semTrust = evaluator.evaluate(authenticationMethod: NSURLAuthenticationMethodServerTrust, serverTrust: nil, host: host)
        #expect(semTrust.0 == .cancelAuthenticationChallenge)
    }

    @Test("Pins são por host: host sem pin segue a validação padrão do sistema")
    func pinsPorHost() {
        let security = TransportSecurity(pinning: .spki(pinsPorHost: [host.uppercased(): [CertificadosDeTeste.hash("servidor-ec")]]))
        let evaluator = TransportSecurityEvaluator(security: security, identityProvider: IdentidadeFixa(nil))

        let cdn = evaluator.evaluate(
            authenticationMethod: NSURLAuthenticationMethodServerTrust,
            serverTrust: CertificadosDeTeste.trust(folha: "servidor-rsa"), host: "imagens.cdn.test"
        )
        #expect(cdn.0 == .performDefaultHandling)
        #expect(cdn.1 == nil)

        // O host pinado (casado sem diferenciar maiúsculas) continua exigindo o pin.
        let api = evaluator.evaluate(
            authenticationMethod: NSURLAuthenticationMethodServerTrust,
            serverTrust: CertificadosDeTeste.trust(folha: "servidor-rsa"), host: host
        )
        #expect(api.0 == .cancelAuthenticationChallenge)
        #expect(security.pinning.pins(forHost: "outro.test") == nil)
        #expect(PinningPolicy.none.pins(forHost: host) == nil)
    }

    // MARK: - Pinning de ponta a ponta (transporte real)

    @Test("Pin recusado chega ao app como .segurancaTransporte, não como .cancelado")
    func pinRecusadoViraSegurancaTransporte() async throws {
        let stub = StubURLProtocol.Stub { _ in .serverTrustChallenge(thenStatus: 200) }
        let security = TransportSecurity(pinning: .spki(pinsPorHost: [stub.host: [CertificadosDeTeste.hash("servidor-ec")]]))
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport(security: security))

        await #expect(throws: NetworkError.segurancaTransporte) {
            try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo"))
        }
    }

    @Test("Host fora da lista de pins passa pelo tratamento padrão no transporte real")
    func hostSemPinPassa() async throws {
        let stub = StubURLProtocol.Stub { _ in .serverTrustChallenge(thenStatus: 204) }
        let security = TransportSecurity(pinning: .spki(pinsPorHost: ["api.outro.test": ["x"]]))
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport(security: security))

        _ = try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo"))
    }

    @Test("Com pinning ligado, cancelar a Task continua dando .cancelado")
    func cancelamentoContinuaCancelado() async throws {
        let stub = StubURLProtocol.Stub { _ in .hang }
        let security = TransportSecurity(pinning: .spki(pinsPorHost: [stub.host: [CertificadosDeTeste.hash("servidor-ec")]]))
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport(security: security))

        let tarefa = Task { try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo")) }
        try await stub.waitUntil { $0.requests.count == 1 }
        tarefa.cancel()
        await #expect(throws: NetworkError.cancelado) { try await tarefa.value }
    }

    @Test("Mapeamento da recusa: só cancelamento que não veio de quem chamou")
    func mapeamentoDaRecusa() {
        let cancelado = URLError(.cancelled)
        #expect((URLSessionTransport.map(cancelado, refusedBySecurity: true, cancelledByCaller: false) as? URLError)?.code == .serverCertificateUntrusted)
        #expect((URLSessionTransport.map(cancelado, refusedBySecurity: true, cancelledByCaller: true) as? URLError)?.code == .cancelled)
        #expect((URLSessionTransport.map(cancelado, refusedBySecurity: false, cancelledByCaller: false) as? URLError)?.code == .cancelled)
        #expect((URLSessionTransport.map(URLError(.timedOut), refusedBySecurity: true, cancelledByCaller: false) as? URLError)?.code == .timedOut)
    }

    // MARK: - Redirect

    @Test("Redirect para outra origem não leva o Authorization")
    func redirectCrossOriginTiraAuthorization() async throws {
        let destino = StubURLProtocol.Stub { _ in .respond(status: 204) }
        let origem = StubURLProtocol.Stub { _ in .redirect(to: destino.baseURL.appending(path: "v1/seguindo")) }
        let client = HTTPClient(baseURL: origem.baseURL, transport: origem.makeTransport())

        _ = try await client.send(Endpoint<EmptyResponse>(path: "/v1/seguindo", headers: ["Authorization": "Bearer segredo"]))

        #expect(origem.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer segredo")
        let redirecionada = try #require(destino.requests.first)
        #expect(redirecionada.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Redirect na mesma origem mantém o Authorization")
    func redirectMesmaOrigemMantem() async throws {
        let stub = StubURLProtocol.Stub { request in
            request.url?.path() == "/antigo"
                ? .redirect(to: URL(string: "https://\(request.url!.host()!)/novo")!)
                : .respond(status: 204)
        }
        let client = HTTPClient(baseURL: stub.baseURL, transport: stub.makeTransport())

        _ = try await client.send(Endpoint<EmptyResponse>(path: "/antigo", headers: ["Authorization": "Bearer segredo"]))

        #expect(stub.requests.map { $0.url?.path() } == ["/antigo", "/novo"])
        #expect(stub.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer segredo")
    }

    @Test("Mesma origem considera scheme, host e porta (com porta padrão)")
    func mesmaOrigem() {
        let base = URL(string: "https://api.test/a")!
        #expect(RedirectPolicy.sameOrigin(base, URL(string: "https://API.test:443/b")!))
        #expect(!RedirectPolicy.sameOrigin(base, URL(string: "http://api.test/b")!))
        #expect(!RedirectPolicy.sameOrigin(base, URL(string: "https://api.test:8443/b")!))
        #expect(!RedirectPolicy.sameOrigin(base, URL(string: "https://cdn.test/b")!))
    }

    // MARK: - mTLS

    @Test("PKCS#12 com a senha certa devolve identidade e cadeia")
    func importaPKCS12() throws {
        let (identity, chain) = try PKCS12Identity.importIdentity(
            from: CertificadosDeTeste.pkcs12(), password: CertificadosDeTeste.manifesto.senhaP12
        )
        var leaf: SecCertificate?
        SecIdentityCopyCertificate(identity, &leaf)
        let certificado = try #require(leaf)
        #expect(SPKIHash.sha256Base64(of: certificado) == CertificadosDeTeste.hash("cliente"))
        #expect(chain.contains { SPKIHash.sha256Base64(of: $0) == CertificadosDeTeste.hash("ca") })

        #expect(chain.contains { SPKIHash.sha256Base64(of: $0) == CertificadosDeTeste.hash("intermediaria-cliente") })

        let credential = PKCS12Identity.credential(identity: identity, chain: chain)
        #expect(credential.identity != nil)
        // Só a intermediária: a folha vai na identidade e a raiz autoassinada o servidor já tem.
        let enviados = credential.certificates.compactMap { SPKIHash.sha256Base64(of: $0 as! SecCertificate) }
        #expect(enviados == [CertificadosDeTeste.hash("intermediaria-cliente")])
    }

    @Test("PKCS#12 com senha errada falha tipado")
    func senhaErrada() {
        #expect(throws: ClientIdentityError.senhaIncorreta) {
            try PKCS12Identity.importIdentity(from: CertificadosDeTeste.pkcs12(), password: "errada")
        }
        #expect(throws: ClientIdentityError.self) {
            try PKCS12Identity.importIdentity(from: Data("lixo".utf8), password: "x")
        }
    }

    @Test("Avaliador com mTLS ligado responde ao desafio de certificado de cliente")
    func avaliadorComMTLS() throws {
        let (identity, chain) = try PKCS12Identity.importIdentity(
            from: CertificadosDeTeste.pkcs12(), password: CertificadosDeTeste.manifesto.senhaP12
        )
        let credencial = PKCS12Identity.credential(identity: identity, chain: chain)
        let security = TransportSecurity(clientIdentity: .pkcs12(keychainLabel: "monitor-cliente-teste"))

        let comIdentidade = TransportSecurityEvaluator(security: security, identityProvider: IdentidadeFixa(credencial))
        let resposta = comIdentidade.evaluate(authenticationMethod: NSURLAuthenticationMethodClientCertificate, serverTrust: nil, host: host)
        #expect(resposta.0 == .useCredential)
        #expect(resposta.1?.identity != nil)

        // Servidor sem pinning ligado: confiança do servidor segue o padrão mesmo com mTLS ligado.
        let servidor = comIdentidade.evaluate(
            authenticationMethod: NSURLAuthenticationMethodServerTrust,
            serverTrust: CertificadosDeTeste.trust(folha: "servidor-rsa"), host: host
        )
        #expect(servidor.0 == .performDefaultHandling)

        let semIdentidade = TransportSecurityEvaluator(security: security, identityProvider: IdentidadeFixa(nil))
        let fallback = semIdentidade.evaluate(authenticationMethod: NSURLAuthenticationMethodClientCertificate, serverTrust: nil, host: host)
        #expect(fallback.0 == .performDefaultHandling)
    }

    // A ida e volta pelo Keychain precisa de app hospedeiro (entitlement): fica em App/Tests (KeychainTests).
}

/// Provedor de identidade fixo para os testes do avaliador.
struct IdentidadeFixa: ClientIdentityProvider, @unchecked Sendable {
    let credential: URLCredential?
    init(_ credential: URLCredential?) { self.credential = credential }
    func credential(forKeychainLabel label: String) -> URLCredential? { credential }
}
