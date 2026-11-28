@testable import APIClient
import Foundation
import Network
import Testing
import TestSupport

/// Rotas do Explorar no `APIFixtureResolver` (`api.md` § Explorar) e decodificação das fixtures novas.
@Suite("Fixtures do Explorar")
struct ExplorarFixturesTests {
    private let resolver = APIFixtureResolver()
    private let base = APIEnvironment.padrao.baseURL

    private func resposta(_ endpoint: Endpoint<some Decodable & Sendable>) throws -> FixtureResponse? {
        resolver.response(for: try endpoint.makeRequest(baseURL: base), store: ContractFixtures.store)
    }

    private func bancada(_ resposta: FixtureResponse?) throws -> BancadaDTO {
        try JSONDecoder.api.decode(BancadaDTO.self, from: try #require(resposta?.body))
    }

    private func busca(_ resposta: FixtureResponse?) throws -> BuscaDTO {
        try JSONDecoder.api.decode(BuscaDTO.self, from: try #require(resposta?.body))
    }

    @Test("bancada sem cursor = p1; com cursor = o arquivo da página")
    func bancadaPorPagina() throws {
        let p1 = try bancada(try resposta(.bancada(uf: "PB", casa: "camara", cursor: nil)))
        #expect(p1.itens.count == 8)
        #expect(p1.proximoCursor == "p2")
        let p2 = try bancada(try resposta(.bancada(uf: "PB", casa: "camara", cursor: "p2")))
        #expect(p2.itens.count == 4)
        #expect(p2.proximoCursor == nil)
        #expect(Set(p1.itens.map(\.id)).isDisjoint(with: p2.itens.map(\.id)))
    }

    @Test("Ordem alfabética nas fixtures das 4 bancadas", arguments: ["PB_camara", "PB_senado", "PE_camara", "PE_senado"])
    func ordemAlfabetica(_ nome: String) throws {
        let dto = try JSONDecoder.api.decode(BancadaDTO.self, from: ContractFixtures.data(named: "bancada_\(nome)_p1.json"))
        let nomes = dto.itens.map(\.nome)
        #expect(nomes == nomes.sorted { $0.compare($1, locale: Locale(identifier: "pt_BR")) == .orderedAscending })
    }

    @Test("UF válida sem arquivo → bancada vazia; cursor sem arquivo → 404 (nil)")
    func ufSemArquivo() throws {
        let sp = try resposta(.bancada(uf: "SP", casa: "senado", cursor: nil))
        #expect(sp?.status == 200)
        let dto = try bancada(sp)
        #expect(dto.uf == "SP")
        #expect(dto.casa == "senado")
        #expect(dto.total == 0)
        #expect(dto.itens.isEmpty)
        #expect(dto.proximoCursor == nil)
        #expect(try resposta(.bancada(uf: "PB", casa: "camara", cursor: "p9")) == nil)
    }

    @Test("UF ou casa inválida → 400 parametro_invalido", arguments: [("XX", "camara"), ("pb", "camara"), ("PB", "assembleia"), ("", "")])
    func parametroInvalido(uf: String, casa: String) throws {
        let r = try resposta(.bancada(uf: uf, casa: casa, cursor: nil))
        #expect(r?.status == 400)
        #expect(String(decoding: try #require(r?.body), as: UTF8.self).contains("parametro_invalido"))
    }

    @Test("Busca normaliza o termo (minúsculas, sem acento, espaços → _)")
    func normalizacao() {
        #expect(APIFixtureResolver.normalizarTermo("Paraíba") == "paraiba")
        #expect(APIFixtureResolver.normalizarTermo("  LÚCIA ") == "lucia")
        #expect(APIFixtureResolver.normalizarTermo("Ana  Ribeiro") == "ana_ribeiro")
    }

    @Test("Termos do contrato acham o arquivo", arguments: [("ana", 1), ("Farias", 2), ("pex", 8), ("Pernambuco", 8), ("lúcia", 1), ("PARAÍBA", 15)])
    func termosComResultado(termo: String, total: Int) throws {
        #expect(try busca(try resposta(.busca(termo))).itens.count == total)
    }

    @Test("Termo sem arquivo (ou com caractere fora do nome de arquivo) → busca__vazio.json")
    func termoSemArquivo() throws {
        #expect(try busca(try resposta(.busca("fulano"))).itens.isEmpty)
        #expect(try busca(try resposta(.busca("../seguindo"))).itens.isEmpty)
    }

    @Test("q com menos de 2 caracteres → 400")
    func termoCurto() throws {
        #expect(try resposta(.busca("a"))?.status == 400)
        #expect(try resposta(.busca(" b "))?.status == 400)
    }

    @Test("Pessoas novas do gerador têm pessoa_{id} e posts_{id}_p1")
    func pessoasNovas() throws {
        let todas = try ["PB_camara_p1", "PB_camara_p2", "PB_senado_p1", "PE_camara_p1", "PE_senado_p1"].flatMap {
            try JSONDecoder.api.decode(BancadaDTO.self, from: ContractFixtures.data(named: "bancada_\($0).json")).itens
        }
        #expect(todas.count == 12 + 3 + 5 + 3)
        for pessoa in todas {
            #expect((try? ContractFixtures.data(named: "pessoa_\(pessoa.id).json")) != nil, "falta pessoa_\(pessoa.id).json")
            #expect((try? ContractFixtures.data(named: "posts_\(pessoa.id)_p1.json")) != nil, "falta posts_\(pessoa.id)_p1.json")
        }
    }
}
