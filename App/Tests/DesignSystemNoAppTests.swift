import DesignSystem
import Testing

/// O DesignSystem é estático; os recursos dele (fontes e String Catalog) chegam ao app num bundle de recursos.
/// Estes testes rodam dentro do app hospedeiro para provar que o bundle foi embutido.
@MainActor
@Suite("DesignSystem dentro do app")
struct DesignSystemNoAppTests {
    @Test("As cinco fontes do DS registram a partir do bundle do app")
    func fontesNoApp() {
        DSFonts.registerIfNeeded()
        #expect(DSFonts.registeredFiles == [
            "IBMPlexMono-Medium.ttf", "IBMPlexMono-Regular.ttf", "IBMPlexMono-SemiBold.ttf",
            "Inter-Variable.ttf", "Newsreader-Variable.ttf",
        ])
    }

    @Test("As strings do DS resolvem em pt-BR no app")
    func stringsNoApp() {
        let seguir = ToggleButtonModel.seguir(nome: "Ana Ribeiro")
        #expect(seguir.accessibilityLabel == "Seguir Ana Ribeiro")
        #expect(FormatoDinheiro.porExtenso(centavos: 840_000_000) == "8,4 milhões de reais")
    }
}
