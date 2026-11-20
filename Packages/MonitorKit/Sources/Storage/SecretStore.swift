import Foundation
import Security
import Synchronization

/// Erro ao ler ou gravar um segredo.
public enum SecretStoreError: Error, Sendable, Equatable {
    case keychain(OSStatus)
    case dadosInvalidos
}

/// Guarda de segredos (token de acesso, chaves). No app: Keychain.
public protocol SecretStore: Sendable {
    func data(for account: String) throws(SecretStoreError) -> Data?
    func set(_ data: Data, for account: String) throws(SecretStoreError)
    func remove(_ account: String) throws(SecretStoreError)
}

extension SecretStore {
    public func string(for account: String) throws(SecretStoreError) -> String? {
        guard let data = try data(for: account) else { return nil }
        guard let string = String(data: data, encoding: .utf8) else { throw .dadosInvalidos }
        return string
    }

    public func set(_ string: String, for account: String) throws(SecretStoreError) {
        try set(Data(string.utf8), for: account)
    }
}

/// Segredos no Keychain como `kSecClassGenericPassword`, acessíveis só neste aparelho e após o 1º desbloqueio.
public struct KeychainSecretStore: SecretStore {
    public let service: String
    public let accessGroup: String?

    public init(service: String = "dev.monitorcidadao.app", accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    public func data(for account: String) throws(SecretStoreError) -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw .keychain(status)
        }
    }

    public func set(_ data: Data, for account: String) throws(SecretStoreError) {
        let query = baseQuery(account)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw .keychain(addStatus) }
        default:
            throw .keychain(status)
        }
    }

    public func remove(_ account: String) throws(SecretStoreError) {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }
}

/// Segredos em memória (testes e previews).
public final class InMemorySecretStore: SecretStore {
    private let storage = Mutex<[String: Data]>([:])

    public init() {}

    public func data(for account: String) throws(SecretStoreError) -> Data? {
        storage.withLock { $0[account] }
    }

    public func set(_ data: Data, for account: String) throws(SecretStoreError) {
        storage.withLock { $0[account] = data }
    }

    public func remove(_ account: String) throws(SecretStoreError) {
        _ = storage.withLock { $0.removeValue(forKey: account) }
    }
}
