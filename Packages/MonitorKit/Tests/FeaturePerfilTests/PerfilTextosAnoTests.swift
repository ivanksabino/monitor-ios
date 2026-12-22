import Domain
@testable import FeaturePerfil
import Testing
import TestSupport

/// BUG-001 (QA r1): ano nunca leva separador de milhar ("2027", nunca "2.027"), na tela e no nome acessível.
@Suite("PerfilTextos — anos sem separador de milhar")
struct PerfilTextosAnoTests {
    let ana = ExemplosDeDominio.pessoa()

    @Test("Chip do mandato: \"Mandato 2027–2031\"")
    func chipMandato() {
        #expect(PerfilTextos.chips(ana)[1].text == "Mandato 2027–2031")
    }

    @Test("Título do Resumo e card da cota usam 2027")
    func resumo() throws {
        let resumo = try #require(ana.resumo)
        #expect(PerfilTextos.tituloResumo(resumo) == "Resumo do mandato em 2027")
        let cota = try #require(PerfilTextos.stats(resumo).first { $0.chave == "cota" })
        #expect(cota.legenda == "da cota em 2027")
        #expect(cota.label.hasSuffix("da cota em 2027"))
    }

    @Test("Em números: chaves e nomes acessíveis com o ano puro")
    func emNumeros() {
        let linhas = PerfilTextos.linhas(ana)
        #expect(linhas[0].chave == "cota_2027")
        #expect(linhas[0].label.hasPrefix("Cota parlamentar em 2027: "))
        #expect(linhas[2].chave == "patrimonio_tse_2026")
        #expect(linhas[2].label.hasPrefix("Patrimônio declarado ao TSE em 2026: "))
    }

    @Test("Nenhum texto do Perfil contém ano agrupado")
    func semAnoAgrupado() throws {
        let resumo = try #require(ana.resumo)
        let textos = PerfilTextos.chips(ana).map(\.text)
            + [PerfilTextos.tituloResumo(resumo)]
            + PerfilTextos.stats(resumo).flatMap { [$0.legenda, $0.label] }
            + PerfilTextos.linhas(ana).flatMap { [$0.chave, $0.label] }
        for texto in textos {
            #expect(!texto.contains("2.02"), "ano agrupado em: \(texto)")
        }
    }
}
