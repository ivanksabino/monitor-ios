import Foundation
import Synchronization

/// Chave tipada de preferência: o tipo do valor e o padrão viajam com a chave.
public struct PreferenceKey<Value: Codable & Sendable>: Sendable {
    public let name: String
    public let defaultValue: Value

    public init(_ name: String, default defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}

/// Preferências não sensíveis do aparelho (nada de segredo aqui: para isso, `SecretStore`).
public protocol Preferences: Sendable {
    func value<Value>(for key: PreferenceKey<Value>) -> Value
    func set<Value>(_ value: Value, for key: PreferenceKey<Value>)
    func remove<Value>(_ key: PreferenceKey<Value>)
    /// Apaga todas as preferências do app ("Apagar dados deste aparelho", D-37). Chaves de Debug (argumentos de
    /// launch como `-fixtures_falha`) não moram aqui e ficam como estão.
    func removeAll()
}

/// Preferências sobre `UserDefaults`. Valores são gravados como JSON, então qualquer `Codable` serve.
public final class UserDefaultsPreferences: Preferences {
    /// `UserDefaults` é documentado como thread-safe, mas não é marcado `Sendable` no SDK.
    nonisolated(unsafe) private let defaults: UserDefaults
    private let prefix: String

    /// - Parameters:
    ///   - defaults: `UserDefaults` usado (testes passam um `suiteName` próprio).
    ///   - prefix: prefixo das chaves gravadas, para não colidir com bibliotecas.
    public init(defaults: UserDefaults = .standard, prefix: String = "monitor.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func value<Value>(for key: PreferenceKey<Value>) -> Value {
        guard let data = defaults.data(forKey: prefix + key.name),
              let value = try? JSONDecoder().decode(Value.self, from: data)
        else { return key.defaultValue }
        return value
    }

    public func set<Value>(_ value: Value, for key: PreferenceKey<Value>) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: prefix + key.name)
    }

    public func remove<Value>(_ key: PreferenceKey<Value>) {
        defaults.removeObject(forKey: prefix + key.name)
    }

    /// Só as chaves com o prefixo do app; as de bibliotecas ficam. `removeObject` não alcança o domínio de
    /// argumentos, então as chaves de Debug passadas no launch continuam valendo.
    public func removeAll() {
        for chave in defaults.dictionaryRepresentation().keys where chave.hasPrefix(prefix) {
            defaults.removeObject(forKey: chave)
        }
    }
}

/// Preferências em memória (testes e previews).
public final class InMemoryPreferences: Preferences {
    private let storage = Mutex<[String: Data]>([:])

    public init() {}

    public func value<Value>(for key: PreferenceKey<Value>) -> Value {
        guard let data = storage.withLock({ $0[key.name] }),
              let value = try? JSONDecoder().decode(Value.self, from: data)
        else { return key.defaultValue }
        return value
    }

    public func set<Value>(_ value: Value, for key: PreferenceKey<Value>) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        storage.withLock { $0[key.name] = data }
    }

    public func remove<Value>(_ key: PreferenceKey<Value>) {
        _ = storage.withLock { $0.removeValue(forKey: key.name) }
    }

    public func removeAll() {
        storage.withLock { $0.removeAll() }
    }
}
