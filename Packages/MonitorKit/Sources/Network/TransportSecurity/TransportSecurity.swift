import Foundation

/// Política de pinning: hashes SHA-256 (base64) do SubjectPublicKeyInfo aceitos, **por host**.
///
/// Só os hosts do mapa são pinados (comparação exata, sem diferenciar maiúsculas). Qualquer outro host
/// que passe pela mesma sessão (redirect, CDN, terceiros) segue a validação padrão do sistema.
public enum PinningPolicy: Sendable, Hashable {
    case none
    case spki(pinsPorHost: [String: Set<String>])

    /// Hashes pinados para o host, ou `nil` se o host não é pinado.
    public func pins(forHost host: String) -> Set<String>? {
        guard case .spki(let pinsPorHost) = self else { return nil }
        let alvo = host.lowercased()
        return pinsPorHost.first { $0.key.lowercased() == alvo }?.value
    }
}

/// Identidade de cliente para mTLS.
public enum ClientIdentity: Sendable, Hashable {
    case none
    /// Identidade importada de um PKCS#12 e guardada no Keychain com este rótulo.
    case pkcs12(keychainLabel: String)
}

/// Segurança de transporte. **O MVP usa `.default` (tudo desligado).**
///
/// Pinning e mTLS estão implementados e testados, mas nenhuma chamada do app os liga.
/// Ligar depois é trocar este valor na raiz de composição (`AppContainer`), sem mexer no resto.
/// Antes de ligar: só com certificado sob controle (não pinar Universal SSL da Cloudflare).
public struct TransportSecurity: Sendable, Hashable {
    public var pinning: PinningPolicy
    public var clientIdentity: ClientIdentity

    public init(pinning: PinningPolicy = .none, clientIdentity: ClientIdentity = .none) {
        self.pinning = pinning
        self.clientIdentity = clientIdentity
    }

    /// Configuração do MVP: sem pinning, sem mTLS.
    public static let `default` = TransportSecurity()

    public var isEnabled: Bool { pinning != .none || clientIdentity != .none }
}
