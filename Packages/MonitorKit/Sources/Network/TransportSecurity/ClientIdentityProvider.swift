import Foundation
import Security

/// Fonte da credencial de cliente (mTLS).
public protocol ClientIdentityProvider: Sendable {
    func credential(forKeychainLabel label: String) -> URLCredential?
}

/// Erros ao importar ou guardar uma identidade PKCS#12.
public enum ClientIdentityError: Error, Sendable, Equatable {
    case senhaIncorreta
    case pacoteInvalido(OSStatus)
    case semIdentidade
    case keychain(OSStatus)
}

/// Importação de identidade a partir de um pacote PKCS#12 (.p12).
public enum PKCS12Identity {
    /// Lê o pacote e devolve a identidade (chave privada + certificado) e a cadeia que veio junto.
    public static func importIdentity(
        from data: Data,
        password: String
    ) throws(ClientIdentityError) -> (identity: SecIdentity, chain: [SecCertificate]) {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)
        switch status {
        case errSecSuccess: break
        case errSecAuthFailed: throw .senhaIncorreta
        default: throw .pacoteInvalido(status)
        }
        guard let first = (items as? [[String: Any]])?.first,
              let rawIdentity = first[kSecImportItemIdentity as String]
        else { throw .semIdentidade }
        let identity = rawIdentity as! SecIdentity   // o CFType devolvido sob esta chave é sempre SecIdentity
        let chain = first[kSecImportItemCertChain as String] as? [SecCertificate] ?? []
        return (identity, chain)
    }

    /// Credencial pronta para responder a um desafio `NSURLAuthenticationMethodClientCertificate`.
    ///
    /// A cadeia enviada leva as intermediárias: sem elas, um certificado de cliente emitido por CA
    /// intermediária é recusado pelo servidor. Saem a própria folha (já vai na identidade) e raízes
    /// autoassinadas (o servidor já as tem).
    public static func credential(identity: SecIdentity, chain: [SecCertificate]) -> URLCredential {
        var leaf: SecCertificate?
        SecIdentityCopyCertificate(identity, &leaf)
        let intermediates = chain.filter { certificate in
            if let leaf, CFEqual(certificate, leaf) { return false }
            return !isSelfSigned(certificate)
        }
        return URLCredential(identity: identity, certificates: intermediates.isEmpty ? nil : intermediates, persistence: .forSession)
    }

    static func isSelfSigned(_ certificate: SecCertificate) -> Bool {
        guard let subject = SecCertificateCopyNormalizedSubjectSequence(certificate),
              let issuer = SecCertificateCopyNormalizedIssuerSequence(certificate)
        else { return false }
        return (subject as Data) == (issuer as Data)
    }
}

/// Lê a identidade do Keychain pelo rótulo (gravada antes com `store(_:chain:label:)`), junto com a cadeia.
public struct KeychainClientIdentityProvider: ClientIdentityProvider {
    /// Serviço do item genérico que guarda a cadeia (DER) de cada identidade, por rótulo.
    /// Certificados soltos (`kSecClassCertificate`) são únicos por emissor+série no Keychain, então
    /// duas identidades com a mesma intermediária brigariam pelo mesmo item; por isso a cadeia vai num item próprio.
    static let chainService = "dev.monitorcidadao.mtls.cadeia"

    public init() {}

    public func credential(forKeychainLabel label: String) -> URLCredential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrLabel as String: label,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let result, CFGetTypeID(result) == SecIdentityGetTypeID()
        else { return nil }
        let identity = result as! SecIdentity   // tipo conferido acima
        return PKCS12Identity.credential(identity: identity, chain: Self.chain(label: label))
    }

    /// Guarda a identidade e a cadeia que veio no PKCS#12 com o rótulo dado (substitui se já existir).
    public static func store(_ identity: SecIdentity, chain: [SecCertificate] = [], label: String) throws(ClientIdentityError) {
        remove(label: label)
        let add: [String: Any] = [
            kSecValueRef as String: identity,
            kSecAttrLabel as String: label,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw .keychain(status) }

        guard !chain.isEmpty else { return }
        let ders = chain.map { SecCertificateCopyData($0) as Data }
        guard let encoded = try? PropertyListEncoder().encode(ders) else { throw .keychain(errSecParam) }
        let addChain: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: chainService,
            kSecAttrAccount as String: label,
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let chainStatus = SecItemAdd(addChain as CFDictionary, nil)
        guard chainStatus == errSecSuccess else { throw .keychain(chainStatus) }
    }

    /// Apaga a identidade e a cadeia do rótulo (não é erro se não existirem).
    public static func remove(label: String) {
        SecItemDelete([kSecClass as String: kSecClassIdentity, kSecAttrLabel as String: label] as CFDictionary)
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: chainService,
            kSecAttrAccount as String: label,
        ] as CFDictionary)
    }

    static func chain(label: String) -> [SecCertificate] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: chainService,
            kSecAttrAccount as String: label,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let ders = try? PropertyListDecoder().decode([Data].self, from: data)
        else { return [] }
        return ders.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    }
}
