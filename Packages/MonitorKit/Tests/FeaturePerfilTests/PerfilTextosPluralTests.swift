import Domain
@testable import FeaturePerfil
import Testing
import TestSupport

/// D-19 / B11: plural pelo String Catalog. No pt-BR o 0 cai na categoria "one" do CLDR ("0 projeto"); as chaves
/// com número ganham a variação "zero" com o texto do plural. Legenda sem número no texto continua escolhida no
/// código (o catálogo não aceita variação de plural sem o número).
@Suite("PerfilTextos — plural")
struct PerfilTextosPluralTests {
    private func projetos(_ quantidade: Int) throws -> PerfilTextos.Stat {
        let base = try #require(ExemplosDeDominio.pessoa().resumo)
        let resumo = ResumoMandato(
            ano: base.ano, presencaPct: base.presencaPct, projetosApresentados: quantidade,
            cota: base.cota, emendasIndicadas: base.emendasIndicadas
        )
        return try #require(PerfilTextos.stats(resumo).first { $0.chave == "projetos" })
    }

    @Test("Projetos: 0 e 2+ no plural, 1 no singular (nome acessível e legenda)", arguments: [
        (0, "0 projetos apresentados", "projetos apresentados"),
        (1, "1 projeto apresentado", "projeto apresentado"),
        (14, "14 projetos apresentados", "projetos apresentados"),
    ])
    func projetos(quantidade: Int, label: String, legenda: String) throws {
        let stat = try projetos(quantidade)
        #expect(stat.label == label)
        #expect(stat.legenda == legenda)
    }

    @Test("Título da presença: última sessão no singular, últimas N sessões no plural")
    func tituloPresenca() {
        #expect(PerfilTextos.tituloPresenca(Array(repeating: true, count: 20)) == "Presença · últimas 20 sessões")
        #expect(PerfilTextos.tituloPresenca([true]) == "Presença · última 1 sessão")
        #expect(PerfilTextos.tituloPresenca([]) == "Presença · últimas 0 sessões")
    }
}
