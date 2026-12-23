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
            cota: base.cota, emendasEmpenhadas: base.emendasEmpenhadas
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

    @Test("Título da presença: último dia com sessão no singular, últimos N dias no plural")
    func tituloPresenca() {
        #expect(PerfilTextos.tituloPresenca(Array(repeating: true, count: 20)) == "Presença · últimos 20 dias com sessão")
        #expect(PerfilTextos.tituloPresenca([true]) == "Presença · último dia com sessão")
        #expect(PerfilTextos.tituloPresenca([]) == "Presença · últimos 0 dias com sessão")
    }
}
