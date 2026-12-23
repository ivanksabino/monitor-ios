import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Testing
import TestSupport

@Suite("Mapeamento DTO → entidade com as fixtures reais")
struct MapeamentoTests {
    private static let pessoas = ["cam-1001", "cam-1002", "sen-2001"]

    @Test("Pessoa cam-1001: centavos viram Dinheiro, data ISO com fuso, mandato e números")
    func pessoa() throws {
        let pessoa = try Pessoa(dto: Fixture.pessoaDTO("cam-1001"))
        #expect(pessoa.id == "cam-1001")
        #expect(pessoa.cargo == .deputadaFederal)
        #expect(pessoa.emExercicio)
        #expect(pessoa.mandato == Mandato(inicio: 2027, fim: 2031, numero: 1))
        #expect(pessoa.resumo == ResumoMandato(
            ano: 2027, presencaPct: 92, projetosApresentados: 14,
            cota: Dinheiro(centavos: 11_234_018), emendasEmpenhadas: Dinheiro(centavos: 840_000_000)
        ))
        let numeros = try #require(pessoa.numeros)
        #expect(pessoa.resumo?.cota?.reais == Decimal(string: "112340.18"))
        #expect(numeros.presencaUltimas?.filter { $0 }.count == 18)
        #expect(numeros.emendasPagas == Dinheiro(centavos: 310_000_000))
        #expect(numeros.emendasEmpenhadas == Dinheiro(centavos: 840_000_000))
        #expect(numeros.patrimonioTSE == Patrimonio(ano: 2026, valor: Dinheiro(centavos: 124_000_000)))
        #expect(numeros.votouComPartidoPct == 94)
        #expect(numeros.fontes == ["Câmara dos Deputados", "TSE", "Portal da Transparência"])
        #expect(pessoa.atualizadoEm == iso("2027-03-12T18:40:00-03:00"))
        #expect(pessoa.resumida == PessoaResumo(id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR"))
    }

    @Test("Toda pessoa das fixtures mapeia", arguments: pessoas)
    func todasAsPessoas(id: String) throws {
        #expect(try Pessoa(dto: Fixture.pessoaDTO(id)).id.rawValue == id)
    }

    @Test("Seguindo: cargos do contrato")
    func seguindo() throws {
        let dto = try JSONDecoder.api.decode(SeguindoDTO.self, from: ContractFixtures.data(named: "seguindo.json"))
        let pessoas = try dto.itens.map { item throws(AppError) in try PessoaResumo(dto: item) }
        #expect(pessoas.map(\.cargo) == [.deputadaFederal, .deputadoFederal, .senadora])
    }

    @Test("Cargo fora do contrato é dado inválido")
    func cargoInvalido() {
        let dto = PessoaResumoDTO(id: "x", nome: "X", cargo: "vereador", partido: "PEX", uf: "PB", iniciais: "X")
        #expect(throws: AppError.dadosInvalidos) { try PessoaResumo(dto: dto) }
    }

    @Test("Posts p1: tipos conhecidos, blocos placar/valor/fonte e bloco desconhecido descartado")
    func postsPagina1() throws {
        let pagina = try Fixture.pagina("cam-1001", 1)
        #expect(pagina.proximoCursor == "p2")
        #expect(pagina.itens.map(\.tipo) == [.apresentou, .votou, .gastou, .discursou])

        let votou = pagina.itens[1]
        #expect(votou.blocos == [
            .placar(sim: 312, nao: 140, abstencao: 0),
            .fonte(texto: "Câmara dos Deputados", url: URL(string: "https://www.camara.leg.br")),
        ])
        #expect(votou.temExplicacao)
        #expect(votou.publicadoEm == iso("2027-03-11T10:00:00-03:00"))
        #expect(votou.pessoaID == "cam-1001")

        #expect(pagina.itens[2].blocos.first == .valorDestaque(Dinheiro(centavos: 3_842_000), rotulo: "gasto"))

        let discursou = pagina.itens[3]
        #expect(discursou.id == "post-cam-1001-04")
        #expect(discursou.blocos == [.fonte(texto: "Câmara dos Deputados", url: URL(string: "https://www.camara.leg.br"))])
    }

    @Test("Posts p2: tipo enquete_futura vira desconhecido (card genérico) com título, corpo e fonte")
    func enqueteFutura() throws {
        let pagina = try Fixture.pagina("cam-1001", 2)
        let post = try #require(pagina.itens.first { $0.id == "post-cam-1001-08" })
        #expect(post.tipo == .desconhecido("enquete_futura"))
        #expect(post.tipo.rawValue == "enquete_futura")
        #expect(post.titulo == "Um tipo de post que esta versão do app ainda não conhece")
        #expect(!post.corpo.isEmpty)
        #expect(post.blocos.count == 1)
    }

    @Test("Toda página das fixtures mapeia; p3 é o fim", arguments: pessoas)
    func todasAsPaginas(id: String) throws {
        let paginas = try (1...3).map { try Fixture.pagina(id, $0) }
        #expect(paginas.map(\.proximoCursor) == ["p2", "p3", nil])
        let ids = paginas.flatMap(\.itens).map(\.id)
        #expect(ids.count == 12)
        #expect(Set(ids).count == 12)
        #expect(paginas.flatMap(\.itens).allSatisfy { $0.pessoaID.rawValue == id })
    }

    // MARK: Números que podem faltar (D-39)

    private func dto(_ campos: String) throws -> PessoaDTO {
        try JSONDecoder.api.decode(PessoaDTO.self, from: Data("""
        {"id":"x","nome":"X","cargo":"senador","partido":"PEX","uf":"PB","iniciais":"X","em_exercicio":true,
         "mandato":{"inicio":2027,"fim":2035}\(campos),"atualizado_em":"2027-03-12T18:40:00-03:00"}
        """.utf8))
    }

    @Test("D-39: tudo ausente vira nil na entidade e volta igual do cache")
    func tudoAusente() throws {
        let dto = try dto("")
        let pessoa = try Pessoa(dto: dto)
        #expect(pessoa.mandato == Mandato(inicio: 2027, fim: 2035, numero: nil))
        #expect(pessoa.resumo == nil)
        #expect(pessoa.numeros == nil)
        #expect(try PessoaRecord(dto: dto, salvoEm: .distantPast).pessoa() == pessoa)
    }

    @Test("D-39: parte ausente fica nil, zero real fica zero, e o cache guarda a diferença")
    func parteAusente() throws {
        let dto = try dto(#","resumo":{"ano":2027,"projetos_apresentados":0,"cota_centavos":0},"numeros":{"votou_com_partido_pct":0,"patrimonio_tse":{"ano":2026}}"#)
        let pessoa = try Pessoa(dto: dto)
        #expect(pessoa.resumo == ResumoMandato(
            ano: 2027, presencaPct: nil, projetosApresentados: 0, cota: Dinheiro(centavos: 0), emendasEmpenhadas: nil
        ))
        #expect(pessoa.numeros == NumerosMandato(
            presencaUltimas: nil, cota: nil, emendasPagas: nil, emendasEmpenhadas: nil,
            patrimonioTSE: nil, votouComPartidoPct: 0, fontes: []
        ))
        #expect(try PessoaRecord(dto: dto, salvoEm: .distantPast).pessoa() == pessoa)
    }

    @Test("D-39: JSON salvo pela versão anterior do app (todos os campos) continua legível")
    func cacheAntigo() throws {
        // Texto literal gravado antes da D-39 (chaves ordenadas, snake_case): não é gerado pelo encoder de hoje.
        let dados = #"{"atualizado_em":"2027-03-12T21:40:00Z","cargo":"deputada_federal","em_exercicio":true,"id":"cam-1001","iniciais":"AR","mandato":{"fim":2031,"inicio":2027,"numero":1},"nome":"Ana Ribeiro","numeros":{"cota_centavos":11234018,"emendas_indicadas_centavos":840000000,"emendas_pagas_centavos":310000000,"fontes":["Câmara dos Deputados","TSE","Portal da Transparência"],"patrimonio_tse":{"ano":2026,"centavos":124000000},"presenca_ultimas":[true,true,true,true,true,false,true,true,true,true,true,true,true,true,false,true,true,true,true,true],"votou_com_partido_pct":94},"partido":"PEX","resumo":{"ano":2027,"cota_centavos":11234018,"emendas_indicadas_centavos":840000000,"presenca_pct":92,"projetos_apresentados":14},"uf":"PB"}"#
        let registro = PessoaRecord(id: "cam-1001", nome: "Ana Ribeiro", dados: dados, atualizadoEm: .distantPast, salvoEm: .distantPast)
        let salva = try registro.pessoa()
        // D-47: a chave antiga das emendas não é lida; o total some (D-39) até a próxima atualização. O resto fica.
        #expect(salva.resumo == ResumoMandato(
            ano: 2027, presencaPct: 92, projetosApresentados: 14, cota: Dinheiro(centavos: 11_234_018), emendasEmpenhadas: nil
        ))
        #expect(salva.numeros?.emendasEmpenhadas == nil)
        #expect(salva.numeros?.emendasPagas == Dinheiro(centavos: 310_000_000))
        #expect(try salva.resumida == Pessoa(dto: Fixture.pessoaDTO("cam-1001")).resumida)
    }

    @Test("Ida e volta pelo cache: registro do banco devolve a mesma entidade, inclusive tipo desconhecido")
    func cache() throws {
        let salvoEm = Date(timeIntervalSince1970: 0)
        let pessoaDTO = try Fixture.pessoaDTO("sen-2001")
        #expect(try PessoaRecord(dto: pessoaDTO, salvoEm: salvoEm).pessoa() == Pessoa(dto: pessoaDTO))

        let pagina = try JSONDecoder.api.decode(PaginaPostsDTO.self, from: ContractFixtures.data(named: "posts_cam-1001_p2.json"))
        for dto in pagina.itens {
            #expect(try PostRecord(dto: dto, salvoEm: salvoEm).post() == Post(dto: dto))
        }
        // O bloco desconhecido é guardado como veio (uma versão nova do app pode entendê-lo).
        let p1 = try JSONDecoder.api.decode(PaginaPostsDTO.self, from: ContractFixtures.data(named: "posts_cam-1001_p1.json"))
        #expect(try PostRecord(dto: p1.itens[3], salvoEm: salvoEm).blocos.contains("bloco_desconhecido_teste"))
    }
}
