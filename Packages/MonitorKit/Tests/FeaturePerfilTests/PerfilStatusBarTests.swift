import CoreGraphics
@testable import FeaturePerfil
import Testing

/// BUG-007 (QA r1): a faixa da status bar só ganha fundo depois que a capa inteira rolou para trás dela.
@MainActor
@Suite("Perfil — fundo da status bar ao rolar")
struct PerfilStatusBarTests {
    @Test("Capa visível (ou puxando para atualizar): sem fundo; capa fora: com fundo", arguments: [
        (CGFloat(-80), false),
        (0, false),
        (149, false),
        (150, true),
        (600, true),
    ])
    func limiar(deslocamento: CGFloat, fora: Bool) {
        #expect(PerfilView.capaSaiuDaTela(deslocamento: deslocamento) == fora)
    }

    @Test("O limiar é a altura da capa abaixo da status bar")
    func limiarIgualACapa() {
        #expect(PerfilView.alturaCapa == 150)
    }
}
