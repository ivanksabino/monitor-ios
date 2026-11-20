import FeatureFlags
import Testing

@Suite("Feature flags locais")
struct FeatureFlagsTests {
    @Test("Sem sobrescrita vale o padrão do catálogo", arguments: FeatureFlag.allCases)
    func padrao(flag: FeatureFlag) {
        #expect(LocalFeatureFlags().isEnabled(flag) == flag.defaultValue)
    }

    @Test("Sobrescrita vence o padrão e pode ser desfeita")
    func sobrescrita() {
        let flags = LocalFeatureFlags(overrides: [.alertas: false])
        #expect(!flags.isEnabled(.alertas))
        flags.set(.alertas, enabled: nil)
        #expect(flags.isEnabled(.alertas))
        flags.set(.perfilEmNumeros, enabled: false)
        #expect(!flags.isEnabled(.perfilEmNumeros))
    }

    @Test("Lê sobrescritas de argumentos de launch")
    func argumentosDeLaunch() {
        let overrides = LocalFeatureFlags.overrides(fromLaunchArguments: [
            "App", "-ff_alertas", "NO", "-ff_perfil_em_numeros", "1", "-ff_inexistente", "YES", "-ff_explicacao_do_post",
        ])
        #expect(overrides == [.alertas: false, .perfilEmNumeros: true])
    }

    @Test("mostraDinheiro: chave literal do contrato (D-31), ligada por padrão e desligável por -ff_mostraDinheiro")
    func mostraDinheiro() {
        #expect(FeatureFlag.mostraDinheiro.rawValue == "mostraDinheiro")
        #expect(LocalFeatureFlags().isEnabled(.mostraDinheiro))
        let overrides = LocalFeatureFlags.overrides(fromLaunchArguments: ["App", "-ff_mostraDinheiro", "NO"])
        #expect(overrides == [.mostraDinheiro: false])
    }
}
