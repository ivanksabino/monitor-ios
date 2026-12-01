import Foundation
import Storage
import Testing

@Suite("Preferências tipadas")
struct PreferencesTests {
    private enum Tema: String, Codable, Sendable { case claro, escuro, sistema }

    private static let tema = PreferenceKey("tema", default: Tema.sistema)
    private static let vezes = PreferenceKey("vezes_aberto", default: 0)
    private static let ultimos = PreferenceKey("ultimos_vistos", default: [String]())

    private static func implementacoes() -> [any Preferences] {
        let suite = "monitor.testes.\(UUID().uuidString)"
        return [UserDefaultsPreferences(defaults: UserDefaults(suiteName: suite)!), InMemoryPreferences()]
    }

    @Test("Sem valor gravado, devolve o padrão da chave")
    func padrao() {
        for preferences in Self.implementacoes() {
            #expect(preferences.value(for: Self.tema) == .sistema)
            #expect(preferences.value(for: Self.vezes) == 0)
            #expect(preferences.value(for: Self.ultimos).isEmpty)
        }
    }

    @Test("Grava, lê e remove qualquer Codable")
    func idaEVolta() {
        for preferences in Self.implementacoes() {
            preferences.set(.escuro, for: Self.tema)
            preferences.set(3, for: Self.vezes)
            preferences.set(["cam-1001", "sen-2001"], for: Self.ultimos)

            #expect(preferences.value(for: Self.tema) == .escuro)
            #expect(preferences.value(for: Self.vezes) == 3)
            #expect(preferences.value(for: Self.ultimos) == ["cam-1001", "sen-2001"])

            preferences.remove(Self.tema)
            #expect(preferences.value(for: Self.tema) == .sistema)
        }
    }

    @Test("removeAll apaga todas as chaves do app e volta aos padrões")
    func removeAll() {
        for preferences in Self.implementacoes() {
            preferences.set(.escuro, for: Self.tema)
            preferences.set(3, for: Self.vezes)
            preferences.removeAll()
            #expect(preferences.value(for: Self.tema) == .sistema)
            #expect(preferences.value(for: Self.vezes) == 0)
        }
    }

    @Test("removeAll no UserDefaults só apaga o prefixo do app (chaves de outras bibliotecas ficam)")
    func removeAllSoPrefixo() {
        let defaults = UserDefaults(suiteName: "monitor.testes.\(UUID().uuidString)")!
        let preferences = UserDefaultsPreferences(defaults: defaults, prefix: "mc.")
        preferences.set(7, for: Self.vezes)
        defaults.set("fica", forKey: "outra.biblioteca")
        preferences.removeAll()
        #expect(defaults.data(forKey: "mc.vezes_aberto") == nil)
        #expect(defaults.string(forKey: "outra.biblioteca") == "fica")
    }

    @Test("UserDefaults grava com prefixo e ignora valor corrompido")
    func prefixoECorrompido() {
        let defaults = UserDefaults(suiteName: "monitor.testes.\(UUID().uuidString)")!
        let preferences = UserDefaultsPreferences(defaults: defaults, prefix: "mc.")
        preferences.set(7, for: Self.vezes)
        #expect(defaults.data(forKey: "mc.vezes_aberto") != nil)

        defaults.set(Data("não é json".utf8), forKey: "mc.vezes_aberto")
        #expect(preferences.value(for: Self.vezes) == 0)
    }
}

@Suite("Segredos em memória")
struct InMemorySecretStoreTests {
    @Test("Grava, lê, sobrescreve e remove")
    func idaEVolta() throws {
        let store = InMemorySecretStore()
        #expect(try store.string(for: "token") == nil)
        try store.set("abc", for: "token")
        try store.set("def", for: "token")
        #expect(try store.string(for: "token") == "def")
        try store.remove("token")
        #expect(try store.data(for: "token") == nil)
    }
}
