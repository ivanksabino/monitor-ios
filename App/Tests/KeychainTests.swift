import Foundation
import Network
import Security
import Storage
import Testing

/// Keychain precisa de app hospedeiro (entitlement de acesso): estes testes rodam dentro do app.
@Suite("Keychain (hospedado no app)", .serialized)
struct KeychainTests {
    @Test("Segredo grava, sobrescreve, lê e remove")
    func segredo() throws {
        let store = KeychainSecretStore(service: "dev.monitorcidadao.app.testes.\(UUID().uuidString)")
        let account = "token"
        defer { try? store.remove(account) }

        #expect(try store.string(for: account) == nil)
        try store.set("primeiro", for: account)
        try store.set("segundo", for: account)
        #expect(try store.string(for: account) == "segundo")
        try store.remove(account)
        #expect(try store.data(for: account) == nil)
        try store.remove(account)   // remover o que não existe não é erro
    }

    @Test("Identidade de cliente (mTLS) vai e volta do Keychain pelo rótulo")
    func identidadeDeCliente() throws {
        let manifesto = try CertificadosDeTeste.manifesto()
        let (identity, chain) = try PKCS12Identity.importIdentity(
            from: Data(contentsOf: CertificadosDeTeste.pasta.appending(path: "cliente.p12")),
            password: manifesto.senhaP12
        )
        let label = "monitor-teste-\(UUID().uuidString)"
        try KeychainClientIdentityProvider.store(identity, chain: chain, label: label)
        defer { KeychainClientIdentityProvider.remove(label: label) }

        let credential = try #require(KeychainClientIdentityProvider().credential(forKeychainLabel: label))
        let lida = try #require(credential.identity)
        var certificado: SecCertificate?
        SecIdentityCopyCertificate(lida, &certificado)
        #expect(SPKIHash.sha256Base64(of: try #require(certificado)) == manifesto.spkiSha256["cliente"])

        // A cadeia volta do Keychain: a intermediária do cliente vai no handshake (sem ela o servidor recusa).
        let enviados = credential.certificates.compactMap { SPKIHash.sha256Base64(of: $0 as! SecCertificate) }
        #expect(!enviados.isEmpty)
        #expect(enviados == [try #require(manifesto.spkiSha256["intermediaria-cliente"])])

        #expect(KeychainClientIdentityProvider().credential(forKeychainLabel: "nao-existe-\(UUID())") == nil)
    }
}

/// Os mesmos certificados de teste do pacote (gerados por `scripts/gerar-certificados-teste.sh`),
/// lidos direto da pasta do repo: o simulador enxerga o disco do Mac.
enum CertificadosDeTeste {
    struct Manifesto: Decodable {
        let senhaP12: String
        let spkiSha256: [String: String]
    }

    static var pasta: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }   // App/Tests/KeychainTests.swift → raiz do repo
        return url.appending(path: "Packages/MonitorKit/Tests/NetworkTests/Certificados")
    }

    static func manifesto() throws -> Manifesto {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Manifesto.self, from: Data(contentsOf: pasta.appending(path: "certificados.json")))
    }
}
