@testable import DesignSystem
import Foundation
import Testing

@Suite("PostCard: casca, blocos, tipo e bloco desconhecidos, nomes acessíveis")
struct PostCardTests {
    private let data = try! Date("2027-03-08T10:00:00-03:00", strategy: .iso8601)

    private func post(
        tipo: PostTipo = .apresentou,
        blocos: [PostBloco] = [],
        temExplicacao: Bool = false
    ) -> PostCardModel {
        PostCardModel(
            id: "post-9001", tipo: tipo, publicadoEm: data,
            titulo: "Quer UBS abertas até as 22h nas cidades maiores",
            corpo: "PL 2210/2027 vale para municípios com mais de 50 mil habitantes.",
            blocos: blocos, temExplicacao: temExplicacao
        )
    }

    // MARK: - Título (h3)

    @Test("Título com nome composto tipo + data longa + título (exemplo do contrato)")
    func tituloComposto() {
        #expect(PostCardAccessibility.headingLabel(post())
            == "Apresentou projeto, 8 de março de 2027. Quer UBS abertas até as 22h nas cidades maiores")
    }

    @Test("Cada tipo conhecido tem o seu texto de chip", arguments: [
        (PostTipo.apresentou, "Apresentou projeto"),
        (.votou, "Votou"),
        (.gastou, "Gastou"),
        (.discursou, "Discursou"),
    ])
    func tiposConhecidos(tipo: PostTipo, texto: String) {
        #expect(PostCardAccessibility.tipoTitulo(tipo) == texto)
        #expect(PostCardAccessibility.headingLabel(post(tipo: tipo)).hasPrefix("\(texto), 8 de março de 2027. "))
    }

    @Test("Link com contexto: Ver explicação + título")
    func linkComContexto() {
        #expect(PostCardAccessibility.explicacaoLabel(post(temExplicacao: true))
            == "Ver explicação: Quer UBS abertas até as 22h nas cidades maiores")
    }

    // MARK: - Placar visível

    @Test("Placar visível: legenda no plural certo e número com separador de milhar pt-BR")
    func placarVisivel() {
        let um = PlacarItem.itens(sim: 1, nao: 1, abstencao: 1)
        #expect(um.map(\.titulo) == ["sim", "não", "abstenção"])
        let muitos = PlacarItem.itens(sim: 1234, nao: 0, abstencao: 4)
        #expect(muitos.map(\.numero) == ["1.234", "0", "4"])
        #expect(muitos.map(\.titulo) == ["sim", "não", "abstenções"])
    }

    @Test("Placar: número em text/ink e cores de gráfico só no marcador")
    func placarCores() {
        #expect(PlacarItem.corDoNumero == DSColor.textInk)
        #expect(PlacarItem.itens(sim: 1, nao: 2, abstencao: 3).map(\.marcador)
            == [DSColor.accent, DSColor.signalNao, DSColor.graphNeutral])
    }

    // MARK: - Tipo desconhecido

    @Test("Tipo desconhecido: card genérico, sem chip, título só com data")
    func tipoDesconhecido() {
        let model = post(tipo: .desconhecido("viajou"))
        #expect(model.isTipoConhecido == false)
        #expect(PostCardAccessibility.tipoTitulo(model.tipo) == nil)
        #expect(PostCardAccessibility.headingLabel(model) == "8 de março de 2027. Quer UBS abertas até as 22h nas cidades maiores")
    }

    @Test("Card genérico mostra só a fonte entre os blocos")
    func genericoSoFonte() {
        let model = post(
            tipo: .desconhecido("viajou"),
            blocos: [.placar(sim: 1, nao: 2, abstencao: 3), .fonte(texto: "TSE", url: nil), .desconhecido("enquete")]
        )
        #expect(model.fontes == [.fonte(texto: "TSE", url: nil)])
    }

    // MARK: - Blocos

    @Test("Bloco desconhecido é ignorado e não entra na árvore")
    func blocoDesconhecido() {
        let model = post(blocos: [.fonte(texto: "Câmara dos Deputados", url: nil), .desconhecido("enquete"), .placar(sim: 1, nao: 0, abstencao: 0)])
        #expect(model.blocosRenderizaveis == [.fonte(texto: "Câmara dos Deputados", url: nil), .placar(sim: 1, nao: 0, abstencao: 0)])
        #expect(PostCardAccessibility.blocoLabel(.desconhecido("enquete")) == nil)
    }

    @Test("Placar é um elemento só, com plural correto")
    func placar() {
        #expect(PostCardAccessibility.blocoLabel(.placar(sim: 312, nao: 120, abstencao: 4))
            == "Placar da votação: 312 votos sim, 120 não e 4 abstenções")
        #expect(PostCardAccessibility.blocoLabel(.placar(sim: 1, nao: 1, abstencao: 1))
            == "Placar da votação: 1 voto sim, 1 não e 1 abstenção")
        // B11 / D-19: no pt-BR o 0 cai na categoria "one" do CLDR; a variação "zero" do catálogo usa o plural.
        #expect(PostCardAccessibility.blocoLabel(.placar(sim: 0, nao: 0, abstencao: 0))
            == "Placar da votação: 0 votos sim, 0 não e 0 abstenções")
    }

    @Test("Legenda visível do placar: 1 abstenção, 0 ou 2+ abstenções (B11)")
    func legendaAbstencao() {
        #expect(PlacarItem.abstencaoTitulo(0) == "abstenções")
        #expect(PlacarItem.abstencaoTitulo(1) == "abstenção")
        #expect(PlacarItem.abstencaoTitulo(4) == "abstenções")
    }

    @Test("Valor em destaque lido por extenso, vírgula e o rótulo (D-22)")
    func valorDestaque() {
        #expect(PostCardAccessibility.blocoLabel(.valorDestaque(centavos: 840_000_000, rotulo: "em emendas empenhadas"))
            == "8,4 milhões de reais, em emendas empenhadas")
        // BUG-008: abaixo de R$ 100 mil o valor vai inteiro, sem "13 mil".
        #expect(PostCardAccessibility.blocoLabel(.valorDestaque(centavos: 1_290_000, rotulo: "gasto"))
            == "12.900 reais, gasto")
    }

    @Test("Fonte leva o prefixo Fonte:")
    func fonte() {
        #expect(PostCardAccessibility.blocoLabel(.fonte(texto: "Câmara dos Deputados", url: URL(string: "https://www.camara.leg.br")))
            == "Fonte: Câmara dos Deputados")
    }
}
