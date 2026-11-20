import CoreGraphics
import DesignSystem
import Foundation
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

    @Test("B5: no escuro, ícones brancos da status bar sobre a capa (accent + faixa escura) têm contraste ≥ 3:1")
    func statusBarNoEscuro() {
        let accent = DSColor.accent.rgb(dark: true, highContrast: false)
        let sem = Self.contraste(0xFFFFFF, accent)
        #expect(sem < 3)   // o problema do B5: accent escuro é claro demais para ícones brancos
        let alpha = CapaListrada.opacidadeFaixaEscura
        let canal = { (deslocamento: UInt32) -> UInt32 in
            UInt32((Double((accent >> deslocamento) & 0xFF) * (1 - alpha)).rounded())
        }
        let comFaixa = (canal(16) << 16) | (canal(8) << 8) | canal(0)
        #expect(Self.contraste(0xFFFFFF, comFaixa) >= 3)
    }

    static func contraste(_ a: UInt32, _ b: UInt32) -> Double {
        func lum(_ c: UInt32) -> Double {
            func canal(_ v: UInt32) -> Double {
                let x = Double(v) / 255
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * canal((c >> 16) & 0xFF) + 0.7152 * canal((c >> 8) & 0xFF) + 0.0722 * canal(c & 0xFF)
        }
        let (l1, l2) = (lum(a), lum(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    @Test("O limiar é a altura da capa abaixo da status bar")
    func limiarIgualACapa() {
        #expect(PerfilView.alturaCapa == 150)
    }
}
