@testable import DesignSystem
import Foundation
import Testing

/// Espaço não separável usado entre "R$" e o número (não quebra linha no meio do valor).
private let nbsp = "\u{00A0}"

@Suite("Formatadores pt-BR: datas, dinheiro e presença")
struct FormatadoresTests {
    // MARK: - Datas

    @Test("Data longa para o leitor e curta para o card, no fuso de Brasília")
    func datas() throws {
        let data = try Date("2027-03-08T10:00:00-03:00", strategy: .iso8601)
        #expect(FormatoData.longa(data) == "8 de março de 2027")
        #expect(FormatoData.curta(data) == "08/03")
    }

    @Test("O fuso decide o dia: 23h30 em Brasília ainda é dia 8")
    func fusoDecideODia() throws {
        let data = try Date("2027-03-09T02:30:00Z", strategy: .iso8601)
        #expect(FormatoData.longa(data) == "8 de março de 2027")
        #expect(FormatoData.longa(data, timeZone: .gmt) == "9 de março de 2027")
    }

    @Test("Dia 1 é ordinal; os outros dias são cardinais (D-25, B10)", arguments: [
        ("2027-03-01T10:00:00-03:00", "1º de março de 2027"),
        ("2027-01-01T00:30:00-03:00", "1º de janeiro de 2027"),
        ("2027-12-01T23:00:00-03:00", "1º de dezembro de 2027"),
        ("2027-03-02T10:00:00-03:00", "2 de março de 2027"),
        ("2027-03-10T10:00:00-03:00", "10 de março de 2027"),
        ("2027-03-21T10:00:00-03:00", "21 de março de 2027"),
        ("2027-03-31T10:00:00-03:00", "31 de março de 2027"),
    ])
    func diaUmOrdinal(iso: String, esperado: String) throws {
        let data = try Date(iso, strategy: .iso8601)
        #expect(FormatoData.longa(data) == esperado)
    }

    @Test("Dia 1 depende do fuso: 1º em Brasília pode ser dia 2 em UTC")
    func diaUmNoFuso() throws {
        let data = try Date("2027-03-02T01:00:00Z", strategy: .iso8601)   // 22h do dia 1 em Brasília
        #expect(FormatoData.longa(data) == "1º de março de 2027")
        #expect(FormatoData.longa(data, timeZone: .gmt) == "2 de março de 2027")
    }

    // MARK: - Dinheiro por extenso (leitor de tela)

    @Test("Por extenso, como pede o contrato", arguments: [
        (11_234_018, "112 mil reais"),
        (840_000_000, "8,4 milhões de reais"),
        (310_000_000, "3,1 milhões de reais"),
        (100_000_000, "1 milhão de reais"),
        (124_000_000, "1,2 milhão de reais"),
        (199_000_000, "2 milhões de reais"),
        (95_000, "950 reais"),
        (100, "1 real"),
        (0, "0 reais"),
        (1, "1 centavo"),
        (50, "50 centavos"),
        (482_000, "4,8 mil reais"),
        (250_000_000_000, "2,5 bilhões de reais"),
        (150_000_000_000, "1,5 bilhão de reais"),
    ])
    func porExtenso(centavos: Int, esperado: String) {
        #expect(FormatoDinheiro.porExtenso(centavos: centavos) == esperado)
    }

    @Test("Arredondar até 1000 sobe de escala (nunca \"1.000 mil\")")
    func promoveEscala() {
        #expect(FormatoDinheiro.porExtenso(centavos: 99_999_000) == "1 milhão de reais")
        #expect(FormatoDinheiro.porExtenso(centavos: 99_970) == "1 mil reais")
        #expect(FormatoDinheiro.compacto(centavos: 99_999_000) == "R$\(nbsp)1 mi")
    }

    @Test("Negativo por extenso")
    func negativoPorExtenso() {
        #expect(FormatoDinheiro.porExtenso(centavos: -840_000_000) == "menos 8,4 milhões de reais")
    }

    // MARK: - Dinheiro visual

    @Test("Compacto visual", arguments: [
        (11_234_018, "R$\(nbsp)112 mil"),
        (840_000_000, "R$\(nbsp)8,4 mi"),
        (310_000_000, "R$\(nbsp)3,1 mi"),
        (95_000, "R$\(nbsp)950"),
        (250_000_000_000, "R$\(nbsp)2,5 bi"),
        (-482_000, "-R$\(nbsp)4,8 mil"),
    ])
    func compacto(centavos: Int, esperado: String) {
        #expect(FormatoDinheiro.compacto(centavos: centavos) == esperado)
    }

    @Test("Completo com centavos e separador de milhar")
    func completo() {
        #expect(FormatoDinheiro.completo(centavos: 11_234_018) == "R$\(nbsp)112.340,18")
        #expect(FormatoDinheiro.completo(centavos: 124_000_000) == "R$\(nbsp)1.240.000,00")
    }

    // MARK: - Destaque do post (BUG-008)

    @Test("Destaque: inteiro abaixo de R$ 100 mil, compacto a partir daí", arguments: [
        (1_290_000, "R$\(nbsp)12.900", "12.900 reais"),
        (3_842_000, "R$\(nbsp)38.420", "38.420 reais"),
        (9_999_900, "R$\(nbsp)99.999", "99.999 reais"),
        (1_290_050, "R$\(nbsp)12.900,50", "12.900,50 reais"),
        (95_000, "R$\(nbsp)950", "950 reais"),
        (100, "R$\(nbsp)1", "1 real"),
        (10_000_000, "R$\(nbsp)100 mil", "100 mil reais"),
        (11_234_018, "R$\(nbsp)112 mil", "112 mil reais"),
        (840_000_000, "R$\(nbsp)8,4 mi", "8,4 milhões de reais"),
        (-1_290_000, "-R$\(nbsp)12.900", "menos 12.900 reais"),
    ])
    func destaque(centavos: Int, visual: String, falado: String) {
        #expect(FormatoDinheiro.destaque(centavos: centavos) == visual)
        #expect(FormatoDinheiro.destaquePorExtenso(centavos: centavos) == falado)
    }

    @Test("Stat cards seguem compactos (o destaque não muda o compacto)")
    func compactoInalterado() {
        #expect(FormatoDinheiro.compacto(centavos: 1_290_000) == "R$\(nbsp)13 mil")
    }

    // MARK: - Presença

    @Test("Resumo de presença do contrato: 18 de 20, ausente no 6º e no 15º")
    func resumoDoContrato() {
        let presencas = (1...20).map { $0 != 6 && $0 != 15 }
        #expect(FormatoPresenca.resumo(presencas) == "Presente em 18 dos últimos 20 dias com sessão; ausente no 6º e no 15º")
        #expect(FormatoPresenca.fracao(presencas) == "18/20")
    }

    @Test("Até 5 ausências, o resumo lista os dias")
    func ausenciasListadas() {
        #expect(FormatoPresenca.resumo([false, true]) == "Presente em 1 dos últimos 2 dias com sessão; ausente no 1º")
        #expect(FormatoPresenca.resumo([false, true, false, true, false])
            == "Presente em 2 dos últimos 5 dias com sessão; ausente no 1º, no 3º e no 5º")
        #expect(FormatoPresenca.resumo((1...20).map { $0 > 5 })
            == "Presente em 15 dos últimos 20 dias com sessão; ausente no 1º, no 2º, no 3º, no 4º e no 5º")
    }

    @Test("Acima de 5 ausências, o resumo conta os dias", arguments: [
        (6, "Presente em 14 dos últimos 20 dias com sessão; ausente em 6 dias"),
        (7, "Presente em 13 dos últimos 20 dias com sessão; ausente em 7 dias"),
    ])
    func ausenciasContadas(ausencias: Int, resumo: String) {
        #expect(FormatoPresenca.resumo((1...20).map { $0 > ausencias }) == resumo)
    }

    @Test("Todos presentes, todos ausentes, um dia só e nenhum dia")
    func extremos() {
        #expect(FormatoPresenca.resumo(Array(repeating: true, count: 20)) == "Presente em todos os últimos 20 dias com sessão")
        #expect(FormatoPresenca.resumo(Array(repeating: false, count: 20)) == "Ausente em todos os últimos 20 dias com sessão")
        #expect(FormatoPresenca.resumo([true]) == "Presente no último dia com sessão")
        #expect(FormatoPresenca.resumo([false]) == "Ausente no último dia com sessão")
        #expect(FormatoPresenca.resumo([]) == "Nenhum dia com sessão registrado")
    }
}
