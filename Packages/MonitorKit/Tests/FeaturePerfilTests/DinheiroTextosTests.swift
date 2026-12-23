import DesignSystem
import Domain
@testable import FeaturePerfil
import Foundation
import Testing
import TestSupport

/// Textos visíveis e falados da seção Dinheiro, conferidos contra `telas/02-dinheiro.md` (casos de QA inclusos).
@Suite("DinheiroTextos")
struct DinheiroTextosTests {
    private let ana = ExemplosDeDominio.dinheiro()

    /// Os 10 meses da fixture `dinheiro_cam-1001`.
    private static let mesesCam1001: [MesCota] = [
        (1, 610_554, "Escritório"), (2, 979_137, "Passagens aéreas"), (3, 1_421_136, "Divulgação"),
        (4, 1_198_297, "Passagens aéreas"), (5, 1_048_495, "Passagens aéreas"), (6, 912_291, "Combustível"),
        (7, 1_358_673, "Passagens aéreas"), (8, 1_290_897, "Divulgação"), (9, 1_142_675, "Passagens aéreas"),
        (10, 1_271_863, "Passagens aéreas"),
    ].map { ExemplosDeDominio.mesCota($0.0, centavos: $0.1, maiorItem: $0.2) }

    @Test("Total, média e o elemento falado do total")
    func total() throws {
        let cota = try #require(ExemplosDeDominio.dinheiro(meses: Self.mesesCam1001).cota)
        #expect(DinheiroTextos.total(cota) == "R$ 112,3 mil")
        #expect(DinheiroTextos.media(cota) == "média de R$ 11,2 mil por mês, de janeiro a outubro")
        #expect(DinheiroTextos.totalFalado(cota) == "112,3 mil reais; média de 11,2 mil reais por mês, de janeiro a outubro")
    }

    @Test("Com um mês só: \"em janeiro\", sem média")
    func umMes() throws {
        let cota = try #require(ExemplosDeDominio.dinheiro(meses: [ExemplosDeDominio.mesCota(1, centavos: 610_554)]).cota)
        #expect(DinheiroTextos.media(cota) == "em janeiro")
        #expect(!DinheiroTextos.totalFalado(cota).contains("média"))
    }

    @Test("Resumo do gráfico, barras e painel do mês")
    func grafico() throws {
        let cota = try #require(ExemplosDeDominio.dinheiro(meses: Self.mesesCam1001).cota)
        #expect(DinheiroTextos.resumoGrafico(cota, ano: 2027)
            == "Gasto da cota por mês em 2027, de janeiro a outubro. Maior em março, 14,2 mil reais; menor em janeiro, 6,1 mil reais.")
        let barras = DinheiroTextos.barras(cota)
        #expect(barras.count == 10)
        #expect(barras[9].accessibilityLabel == "Outubro, 12,7 mil reais")
        #expect(barras[9].testID == "dinheiro_cota_mes_2027-10")
        #expect(barras[2].proporcao == 1)
        #expect(barras.map(\.sigla).joined() == "JFMAMJJASO")
        #expect(DinheiroTextos.grupoMeses == "Escolha um mês")

        let outubro = ExemplosDeDominio.mesCota(10, centavos: 1_271_863, nota: "Notas de outubro ainda podem chegar nos próximos meses.")
        #expect(DinheiroTextos.tituloDetalhe(outubro) == "Outubro: R$ 12,7 mil")
        #expect(DinheiroTextos.restoDoDetalhe(outubro) == "Maior item: Passagens aéreas. Notas de outubro ainda podem chegar nos próximos meses.")
        #expect(DinheiroTextos.detalheFalado(outubro).hasPrefix("Outubro: 12,7 mil reais. Maior item: Passagens aéreas."))
        let semNota = ExemplosDeDominio.mesCota(4, centavos: 1_198_297)
        #expect(DinheiroTextos.restoDoDetalhe(semNota) == "Maior item: Passagens aéreas.")
    }

    @Test("Categorias e fornecedores: uma frase por linha (plural D-19)")
    func linhas() throws {
        let cota = try #require(ana.cota)
        let categorias = DinheiroTextos.categorias(cota)
        #expect(categorias[0].label == "Passagens aéreas, 48,1 mil reais, 43% da cota")
        #expect(categorias[0].valor == "R$ 48,1 mil")
        // id desconhecido mostra o nome igual.
        #expect(categorias[1].titulo == "Pedágio")
        let fornecedor = DinheiroTextos.fornecedores(cota)[0]
        #expect(fornecedor.detalhe == "Passagens · 31 notas")
        #expect(fornecedor.label == "Agência Voa Mais Ltda, passagens, 31 notas, 29,7 mil reais")
        #expect(L10n.tr("dinheiro.notas \(1)") == "1 nota")
    }

    @Test("CPF do fornecedor (D-42): linha própria e label nome, CPF, categoria, notas, valor; sem CPF nada muda")
    func fornecedorComCPF() throws {
        let cota = try #require(ExemplosDeDominio.dinheiro(fornecedores: [
            Fornecedor(id: "f1", nome: "Joana Teles Prado", categoria: "Divulgação", notas: 9, valor: Dinheiro(centavos: 1_819_738), cpf: "111.222.333-00"),
            Fornecedor(id: "f2", nome: "Posto Rota Sul Ltda", categoria: "Combustível", notas: 1, valor: Dinheiro(centavos: 1_178_242)),
        ]).cota)
        let linhas = DinheiroTextos.fornecedores(cota)
        #expect(linhas[0].detalhe == "Divulgação · 9 notas")
        #expect(linhas[0].documento == "CPF 111.222.333-00")
        #expect(linhas[0].label == "Joana Teles Prado, CPF 111.222.333-00, divulgação, 9 notas, 18,2 mil reais")
        #expect(linhas[1].documento == nil)
        #expect(linhas[1].label == "Posto Rota Sul Ltda, combustível, 1 nota, 11,8 mil reais")
    }

    @Test("Ver notas muda com a casa e com o plural")
    func verNotas() {
        #expect(DinheiroTextos.verNotas(total: 214, casa: .camara) == "Ver as 214 notas na Câmara")
        #expect(DinheiroTextos.verNotas(total: 176, casa: .senado) == "Ver as 176 notas no Senado")
        #expect(DinheiroTextos.verNotas(total: 1, casa: .camara) == "Ver a 1 nota na Câmara")
    }

    @Test("Emendas: destaques D-22, progresso, legenda por faixa e destinos pagos (D-47)")
    func emendas() throws {
        let emendas = try #require(ana.emendas)
        #expect(DinheiroTextos.valorVisual(emendas.empenhadas) == "R$ 8,4 mi")
        #expect(DinheiroTextos.empenhadasFalado(emendas) == "8,4 milhões de reais, empenhados em emendas")
        #expect(DinheiroTextos.pagasFalado(emendas) == "3,1 milhões de reais, já pagos")
        #expect(DinheiroTextos.progressoFalado(emendas) == "37% do valor empenhado em emendas já foi pago")
        #expect(DinheiroTextos.legendaEmendas(emendas) == "37% pago. O resto depende do governo federal liberar.")
        let zero = Emendas(empenhadas: Dinheiro(centavos: 1), pagas: Dinheiro(centavos: 0), pagoPct: 0, porDestino: [], outros: nil)
        #expect(DinheiroTextos.legendaEmendas(zero) == "Nada pago ainda. O pagamento depende do governo federal liberar.")
        let tudo = Emendas(empenhadas: Dinheiro(centavos: 1), pagas: Dinheiro(centavos: 1), pagoPct: 100, porDestino: [], outros: nil)
        #expect(DinheiroTextos.legendaEmendas(tudo) == "Tudo pago.")

        // O mesmo estado se repete (saúde e educação): o id é a posição. Destino sem UF mostra o nome igual.
        let destinos = DinheiroTextos.destinos(emendas)
        #expect(destinos.map(\.id) == ["1", "2", "3", DinheiroTextos.idOutros])
        #expect(destinos.map(\.titulo)
            == ["Paraíba · saúde", "Paraíba · educação", "Vários estados · assistência social", "Outros 2 destinos"])
        #expect(destinos.map(\.valor) == ["R$ 2,4 mi", "R$ 200 mil", "R$ 100 mil", "R$ 400 mil"])
        #expect(destinos.map(\.label) == [
            "Paraíba, saúde, 2,4 milhões de reais pagos", "Paraíba, educação, 200 mil reais pagos",
            "Vários estados, assistência social, 100 mil reais pagos", "Outros 2 destinos, 400 mil reais pagos",
        ])
    }

    @Test("Emendas: um destino restante é \"Outro destino\", sem número")
    func outroDestino() {
        let emendas = Emendas(
            empenhadas: Dinheiro(centavos: 1), pagas: Dinheiro(centavos: 1), pagoPct: 100, porDestino: [],
            outros: OutrosDestinos(destinos: 1, pagas: Dinheiro(centavos: 40_000_000))
        )
        #expect(DinheiroTextos.destinos(emendas).map(\.titulo) == ["Outro destino"])
        #expect(DinheiroTextos.destinos(emendas).map(\.label) == ["Outro destino, 400 mil reais pagos"])
    }

    @Test("Patrimônio: valor primeiro (D-22), variação e gênero do cargo")
    func patrimonio() throws {
        let declarado = try #require(ana.patrimonio)
        let blocos = DinheiroTextos.blocos(declarado)
        #expect(blocos.map(\.legenda) == ["Eleição 2022", "Eleição 2026"])
        #expect(blocos[0].valor == "R$ 980 mil")
        #expect(blocos[1].label == "1,24 milhão de reais, declarado ao TSE na eleição de 2026")

        #expect(DinheiroTextos.notaPatrimonio(declarado, cargo: .deputadaFederal)
            == "Alta de 27%. Quem declara é a própria candidata; o TSE publica, mas não confere os valores.")
        let baixa = PatrimonioDeclarado(declaracoes: declarado.declaracoes, variacaoPct: -4)
        #expect(DinheiroTextos.notaPatrimonio(baixa, cargo: .deputadoFederal)
            == "Baixa de 4%. Quem declara é o próprio candidato; o TSE publica, mas não confere os valores.")
        let igual = PatrimonioDeclarado(declaracoes: declarado.declaracoes, variacaoPct: 0)
        #expect(DinheiroTextos.notaPatrimonio(igual, cargo: .senador).hasPrefix("Sem variação. Quem declara é o próprio candidato"))
        let uma = PatrimonioDeclarado(declaracoes: [DeclaracaoBens(eleicao: 2026, valor: Dinheiro(centavos: 98_000_000))], variacaoPct: nil)
        #expect(DinheiroTextos.notaPatrimonio(uma, cargo: .senadora)
            == "Quem declara é a própria candidata; o TSE publica, mas não confere os valores.")
    }

    @Test("Como ler: deputados na Câmara, senadores no Senado")
    func comoLer() {
        #expect(DinheiroTextos.comoLer(casa: .camara).contains("igual para todos os deputados"))
        #expect(DinheiroTextos.comoLer(casa: .senado).contains("igual para todos os senadores"))
        #expect(DinheiroTextos.comoLerTitulo == "Como ler")
    }

    @Test("Fontes: data por extenso (D-25), frequências, e sem o ponto médio no falado")
    func fontes() {
        #expect(DinheiroTextos.fontes(ana.fontes)
            == "Fontes: Câmara dos Deputados (cota, atualizada em 19 de novembro de 2027) · Portal da Transparência (emendas, semanal) · TSE (patrimônio, a cada eleição)")
        let falado = DinheiroTextos.fontesFaladas(ana.fontes)
        #expect(!falado.contains("·"))
        #expect(falado == "Fontes: Câmara dos Deputados (cota, atualizada em 19 de novembro de 2027), Portal da Transparência (emendas, semanal) e TSE (patrimônio, a cada eleição)")
    }

    @Test("Estados: títulos, vazio, erro e aviso de cache com data por extenso")
    func estados() {
        #expect(DinheiroTextos.titulo == "Dinheiro")
        #expect(DinheiroTextos.tituloCota(ano: 2027) == "Cota parlamentar em 2027")
        #expect(DinheiroTextos.vazio(ano: 2027) == "Ainda não há dados de dinheiro desta pessoa em 2027.")
        #expect(DinheiroTextos.cotaVazia(ano: 2027) == "Nenhum gasto da cota registrado em 2027 até agora.")
        #expect(DinheiroTextos.emendasVazio(ano: 2027) == "Nenhuma emenda empenhada em 2027.")
        #expect(DinheiroTextos.patrimonioVazio == "Nenhuma declaração de bens encontrada no TSE.")
        #expect(DinheiroTextos.mensagemErro == "Não foi possível carregar os dados de dinheiro.")
        #expect(DinheiroTextos.carregando == "Carregando dinheiro")
        #expect(DinheiroTextos.avisoCache(ExemplosDeDominio.atualizacaoDinheiro) == "Mostrando dados salvos de 19 de novembro de 2027")
    }
}
