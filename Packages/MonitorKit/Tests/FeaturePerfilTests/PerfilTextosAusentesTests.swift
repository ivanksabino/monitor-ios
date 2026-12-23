import DesignSystem
import Domain
@testable import FeaturePerfil
import Testing
import TestSupport

/// D-39: número ausente some; zero que veio do servidor aparece como zero.
@Suite("PerfilTextos — números ausentes (D-39)")
struct PerfilTextosAusentesTests {
    private func resumo(
        ano: Int? = nil, presenca: Int? = nil, projetos: Int? = nil, cota: Int? = nil, emendas: Int? = nil
    ) -> ResumoMandato {
        ResumoMandato(
            ano: ano, presencaPct: presenca, projetosApresentados: projetos,
            cota: cota.map(Dinheiro.init(centavos:)), emendasEmpenhadas: emendas.map(Dinheiro.init(centavos:))
        )
    }

    private func numeros(
        presencas: [Bool]? = nil, cota: Int? = nil, pagas: Int? = nil, empenhadas: Int? = nil,
        patrimonio: Patrimonio? = nil, partido: Int? = nil, fontes: [String] = []
    ) -> NumerosMandato {
        NumerosMandato(
            presencaUltimas: presencas, cota: cota.map(Dinheiro.init(centavos:)),
            emendasPagas: pagas.map(Dinheiro.init(centavos:)), emendasEmpenhadas: empenhadas.map(Dinheiro.init(centavos:)),
            patrimonioTSE: patrimonio, votouComPartidoPct: partido, fontes: fontes
        )
    }

    @Test("Chips: sem mandato.numero ficam exercício e período")
    func chips() {
        #expect(PerfilTextos.chips(ExemplosDeDominio.pessoaSemNumeros()).map(\.text) == ["Em exercício", "Mandato 2027–2031"])
        #expect(PerfilTextos.chips(ExemplosDeDominio.pessoa()).map(\.text) == ["Em exercício", "Mandato 2027–2031", "1º mandato"])
    }

    @Test("Resumo: ausente ou só com o ano não tem card")
    func resumoVazio() {
        #expect(PerfilTextos.stats(nil).isEmpty)
        #expect(PerfilTextos.stats(resumo(ano: 2027)).isEmpty)
    }

    @Test("Resumo: cada campo some sozinho")
    func resumoParcial() {
        #expect(PerfilTextos.stats(resumo(presenca: 92)).map(\.chave) == ["presenca"])
        #expect(PerfilTextos.stats(resumo(projetos: 14)).map(\.chave) == ["projetos"])
        #expect(PerfilTextos.stats(resumo(ano: 2027, cota: 100)).map(\.chave) == ["cota"])
        #expect(PerfilTextos.stats(resumo(emendas: 100)).map(\.chave) == ["emendas"])
        #expect(PerfilTextos.stats(resumo(ano: 2027, projetos: 1, emendas: 100)).map(\.chave) == ["projetos", "emendas"])
    }

    @Test("Resumo: zero real aparece nos quatro cards")
    func resumoZero() {
        let stats = PerfilTextos.stats(resumo(ano: 2027, presenca: 0, projetos: 0, cota: 0, emendas: 0))
        #expect(stats.map(\.chave) == ["presenca", "projetos", "cota", "emendas"])
        #expect(stats[0].valor == "0%")
        #expect(stats[1].valor == "0")
    }

    @Test("Resumo sem o ano: os textos perdem só o ano")
    func resumoSemAno() throws {
        let semAno = resumo(presenca: 92, cota: 11_234_018)
        #expect(PerfilTextos.tituloResumo(semAno) == "Resumo do mandato")
        let cota = try #require(PerfilTextos.stats(semAno).last)
        #expect(cota.chave == "cota")
        #expect(cota.legenda == "da cota")
        #expect(cota.label == "112 mil reais da cota")
    }

    @Test("Em números: ausente ou só com fontes não tem grade nem linha")
    func numerosVazio() {
        for pessoa in [ExemplosDeDominio.pessoaSemNumeros(), ExemplosDeDominio.pessoaSemNumeros(numeros: numeros(presencas: [], fontes: ["TSE"]))] {
            #expect(PerfilTextos.presencas(pessoa) == nil)
            #expect(PerfilTextos.linhas(pessoa).isEmpty)
        }
    }

    @Test("Em números: cada linha some sozinha")
    func numerosParcial() {
        func chaves(_ numeros: NumerosMandato, ano: Int? = 2027) -> [String] {
            PerfilTextos.linhas(ExemplosDeDominio.pessoaSemNumeros(resumo: resumo(ano: ano), numeros: numeros)).map(\.chave)
        }
        #expect(chaves(numeros(cota: 100)) == ["cota_2027"])
        #expect(chaves(numeros(cota: 100), ano: nil) == ["cota"])
        #expect(chaves(numeros(pagas: 100, empenhadas: 200)) == ["emendas_pagas"])
        #expect(chaves(numeros(pagas: 100)) == ["emendas_pagas"])
        #expect(chaves(numeros(empenhadas: 200)).isEmpty)
        #expect(chaves(numeros(patrimonio: Patrimonio(ano: 2026, valor: Dinheiro(centavos: 1)))) == ["patrimonio_tse_2026"])
        #expect(chaves(numeros(partido: 94)) == ["votou_com_partido"])
    }

    @Test("Em números: cota sem o ano e emendas só com as pagas")
    func numerosTextosParciais() throws {
        let linhas = PerfilTextos.linhas(ExemplosDeDominio.pessoaSemNumeros(numeros: numeros(cota: 11_234_018, pagas: 310_000_000)))
        try #require(linhas.count == 2)
        #expect(linhas[0].label == "Cota parlamentar: 112 mil reais")
        #expect(linhas[1].valor == FormatoDinheiro.compacto(centavos: 310_000_000))
        #expect(linhas[1].label == "Emendas pagas: \(FormatoDinheiro.porExtenso(centavos: 310_000_000))")
    }

    @Test("Emendas empenhadas no Resumo e em Em números (D-47)")
    func emendasEmpenhadas() throws {
        let stat = try #require(PerfilTextos.stats(resumo(emendas: 840_000_000)).first)
        #expect(stat.legenda == "em emendas empenhadas")
        #expect(stat.label == "8,4 milhões de reais em emendas empenhadas")
        let pessoa = ExemplosDeDominio.pessoaSemNumeros(numeros: numeros(pagas: 310_000_000, empenhadas: 840_000_000))
        #expect(PerfilTextos.linhas(pessoa).map(\.label) == ["Emendas pagas: 3,1 milhões de reais de 8,4 milhões de reais empenhados"])
    }

    @Test("Em números: zero real aparece, e ausente em todos os dias é dado")
    func numerosZero() {
        let pessoa = ExemplosDeDominio.pessoaSemNumeros(
            resumo: resumo(ano: 2027), numeros: numeros(presencas: [false, false], cota: 0, pagas: 0, empenhadas: 0, partido: 0)
        )
        #expect(PerfilTextos.presencas(pessoa) == [false, false])
        #expect(PerfilTextos.linhas(pessoa).map(\.chave) == ["cota_2027", "emendas_pagas", "votou_com_partido"])
        #expect(PerfilTextos.linhas(pessoa).last?.valor == "0%")
    }

    @Test("Texto do segmento sem números")
    func aviso() {
        #expect(PerfilTextos.numerosIndisponiveis == "Ainda não temos estes números.")
    }
}
