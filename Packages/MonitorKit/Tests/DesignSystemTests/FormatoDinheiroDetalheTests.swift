@testable import DesignSystem
import Foundation
import SwiftUI
import Testing

/// Formatador da seção Dinheiro (`telas/02-dinheiro.md` § Formatação): mesma tabela no Android
/// (`MonitorFormat.moedaCompactaDetalhe` / `moedaPorExtensoDetalhe`).
@Suite("FormatoDinheiro detalhe, meses e componentes da seção Dinheiro")
struct FormatoDinheiroDetalheTests {
    @Test("Tabela do contrato: visual e falado", arguments: [
        (11_234_018, "R$ 112,3 mil", "112,3 mil reais"),
        (15_400_090, "R$ 154 mil", "154 mil reais"),
        (124_000_000, "R$ 1,24 mi", "1,24 milhão de reais"),
        (90_000_000, "R$ 900 mil", "900 mil reais"),
        (99_996_000, "R$ 1 mi", "1 milhão de reais"),
        (840_000_000, "R$ 8,4 mi", "8,4 milhões de reais"),
        (95_000, "R$ 950", "950 reais"),
        (1_200_000, "R$ 12 mil", "12 mil reais"),            // "R$ 12,0 mil" do protótipo vira "R$ 12 mil"
        (1_271_863, "R$ 12,7 mil", "12,7 mil reais"),
        (610_554, "R$ 6,1 mil", "6,1 mil reais"),
        (120_000_000, "R$ 1,2 mi", "1,2 milhão de reais"),
        (40_000_000, "R$ 400 mil", "400 mil reais"),
        (1_210_000_000, "R$ 12,1 mi", "12,1 milhões de reais"),
        (250_000_000_000, "R$ 2,5 bi", "2,5 bilhões de reais"),
    ])
    func tabela(centavos: Int, visual: String, falado: String) {
        #expect(FormatoDinheiro.compactoDetalhe(centavos: centavos) == visual)
        #expect(FormatoDinheiro.porExtensoDetalhe(centavos: centavos) == falado)
    }

    @Test("Meio para cima: 112,35 mil → 112,4 mil; 1,245 mi → 1,25 mi")
    func meioParaCima() {
        #expect(FormatoDinheiro.compactoDetalhe(centavos: 11_235_000) == "R$ 112,4 mil")
        #expect(FormatoDinheiro.compactoDetalhe(centavos: 124_500_000) == "R$ 1,25 mi")
    }

    @Test("O compacto de sempre não muda (stat cards)")
    func compactoIntacto() {
        #expect(FormatoDinheiro.compacto(centavos: 11_234_018) == "R$ 112 mil")
        #expect(FormatoDinheiro.compacto(centavos: 124_000_000) == "R$ 1,2 mi")
    }

    @Test("Percentual inteiro, meio para cima, calculado no app", arguments: [
        (4_811_722, 11_234_018, 43),
        (2_461_595, 11_234_018, 22),
        (428_912, 11_234_018, 4),
        (1, 2, 50),
        (5, 0, 0),
    ])
    func percentual(parte: Int, total: Int, esperado: Int) {
        #expect(FormatoDinheiro.percentual(parte, de: total) == esperado)
    }

    @Test("Meses em pt-BR: nome, inicial maiúscula e sigla")
    func meses() {
        #expect(FormatoData.nomeDoMes(3) == "março")
        #expect(FormatoData.nomeDoMesInicial(10) == "Outubro")
        #expect((1...12).map(FormatoData.siglaDoMes).joined() == "JFMAMJJASOND")
        #expect(FormatoData.nomeDoMes(13) == "")
    }

    @Test("MonthBarChart vira lista em tamanho de acessibilidade (D-27)")
    func listaEmAX() {
        #expect(!MonthBarChart.usaLista(.xxxLarge))
        #expect(MonthBarChart.usaLista(.accessibility1))
        #expect(MonthBarChart.usaLista(.accessibility5))
    }

    @Test("NoteCard é um elemento com overline e texto; link externo com o texto visível primeiro e o aviso no fim (D-33)")
    func notaELink() {
        #expect(NoteCard.accessibilityLabel(overline: "Como ler", text: "Cota não é salário.") == "Como ler. Cota não é salário.")
        #expect(FormatoLinkExterno.nome("Ver as 214 notas na Câmara") == "Ver as 214 notas na Câmara. Abre fora do app")
    }

    @Test("ProportionBar limita a fração a 0...1")
    func fracao() {
        #expect(ProportionBar.clamped(-1) == 0)
        #expect(ProportionBar.clamped(0.37) == 0.37)
        #expect(ProportionBar.clamped(3) == 1)
        #expect(ProportionBar.clamped(.nan) == 0)
    }
}
