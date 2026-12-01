@testable import APIClient
import Foundation
import Network
import Testing
import TestSupport

/// Rotas do Entenda no `APIFixtureResolver` (`api.md` § Entenda) e decodificação tolerante das fixtures.
@Suite("Fixtures do Entenda")
struct EntendaFixturesTests {
    private let resolver = APIFixtureResolver()
    private let base = APIEnvironment.padrao.baseURL

    private func resposta(_ endpoint: Endpoint<some Decodable & Sendable>) throws -> FixtureResponse? {
        resolver.response(for: try endpoint.makeRequest(baseURL: base), store: ContractFixtures.store)
    }

    @Test("GET /v1/entenda serve entenda.json: 3 esferas em ordem, estadual sem 'onde', Judiciário municipal não existe")
    func entenda() throws {
        let r = try resposta(.entenda())
        #expect(r?.status == 200)
        let dto = try JSONDecoder.api.decode(EntendaDTO.self, from: try #require(r?.body))
        #expect(dto.esferas.map(\.esfera) == ["federal", "estadual", "municipal"])
        #expect(dto.esferas.map(\.onde) == ["Brasil", nil, "Sua cidade"])
        #expect(dto.esferas.allSatisfy { $0.poderes.map(\.poder) == ["executivo", "legislativo", "judiciario"] })
        #expect(dto.esferas.allSatisfy { $0.mito != nil })
        let judiciarioMunicipal = try #require(dto.esferas.last?.poderes.last)
        #expect(!judiciarioMunicipal.existe)
        #expect(judiciarioMunicipal.blocos.map(\.tipo) == ["faz", "voce_pode"])
        #expect(dto.esferas.first?.poderes[1].link == EntendaDTO.LinkDTO(destino: "explorar", texto: "Ver a bancada do seu estado"))
        #expect(dto.leituras.map(\.id) == ["direitos-e-deveres", "lei-de-acesso", "quem-resolve"])
        #expect(dto.atualizadoEm == ISO8601DateFormatter().date(from: "2027-03-12T18:40:00-03:00"))
    }

    @Test("Cada leitura listada tem fixture e decodifica", arguments: ["direitos-e-deveres", "lei-de-acesso", "quem-resolve"])
    func leituras(_ id: String) throws {
        let r = try resposta(.leitura(id))
        #expect(r?.status == 200)
        let dto = try JSONDecoder.api.decode(LeituraDTO.self, from: try #require(r?.body))
        #expect(dto.id == id)
        #expect(!dto.titulo.isEmpty)
        #expect(dto.blocos.first?.tipo == "titulo")
        #expect(!dto.fontes.isEmpty)
        #expect(dto.fontes.allSatisfy { $0.url?.hasPrefix("https://") == true })
    }

    @Test("Leituras do Sobre da aba Você (api.md § Você) têm fixture e decodificam", arguments: [
        ("fontes-e-metodologia", "Fontes e metodologia"), ("como-usamos-ia", "Como usamos IA nos posts"),
    ])
    func leiturasDoSobre(_ id: String, titulo: String) throws {
        let r = try resposta(.leitura(id))
        #expect(r?.status == 200)
        let dto = try JSONDecoder.api.decode(LeituraDTO.self, from: try #require(r?.body))
        #expect(dto.id == id)
        #expect(dto.titulo == titulo)
        #expect(!dto.blocos.isEmpty)
        #expect(!dto.fontes.isEmpty)
        #expect(dto.fontes.allSatisfy { $0.url?.hasPrefix("https://") == true })
    }

    @Test("Leitura inexistente ou caminho fora do contrato → nil (404)")
    func inexistente() throws {
        #expect(try resposta(.leitura("nao-existe")) == nil)
        #expect(try resposta(.leitura("../entenda")) == nil)
        let outra = Endpoint<EntendaDTO>(path: "/v1/entenda/outra/coisa")
        #expect(try resposta(outra) == nil)
    }

    @Test("Bloco e link desconhecidos não derrubam; poder e esfera malformados são pulados")
    func tolerancia() throws {
        let json = """
        {
          "esferas": [
            { "esfera": "federal", "onde": "Brasil", "nota": "n", "campo_novo": 1,
              "poderes": [
                { "poder": "executivo", "nome": "Presidência", "quem": "q", "existe": true,
                  "blocos": [ { "tipo": "faz", "texto": "a" }, { "tipo": "artigo", "texto": "Art. 84" }, { "tipo": "faz" } ],
                  "link": { "destino": 3 } },
                { "nome": "sem poder" }
              ],
              "mito": { "pergunta": "p" } },
            { "onde": "sem esfera" }
          ],
          "leituras": [ { "id": "x", "titulo": "X" }, { "id": 1 } ]
        }
        """
        let dto = try JSONDecoder.api.decode(EntendaDTO.self, from: Data(json.utf8))
        #expect(dto.atualizadoEm == nil)
        #expect(dto.esferas.count == 1)
        let poder = try #require(dto.esferas.first?.poderes.first)
        #expect(dto.esferas.first?.poderes.count == 1)
        #expect(poder.blocos.map(\.tipo) == ["faz", "artigo"])
        #expect(poder.link == nil)
        #expect(dto.esferas.first?.mito == nil)
        #expect(dto.leituras.map(\.id) == ["x"])
    }

    @Test("Ida e volta pelo JSONEncoder.api (o cache guarda o DTO)")
    func idaEVolta() throws {
        let dto = try JSONDecoder.api.decode(EntendaDTO.self, from: ContractFixtures.data(named: "entenda.json"))
        let deNovo = try JSONDecoder.api.decode(EntendaDTO.self, from: JSONEncoder.api.encode(dto))
        #expect(deNovo == dto)
        let leitura = try JSONDecoder.api.decode(LeituraDTO.self, from: ContractFixtures.data(named: "leitura_quem-resolve.json"))
        #expect(try JSONDecoder.api.decode(LeituraDTO.self, from: JSONEncoder.api.encode(leitura)) == leitura)
    }

    @Test("Endpoints no caminho do contrato, id como um segmento só")
    func caminhos() throws {
        #expect(try Endpoint<EntendaDTO>.entenda().makeRequest(baseURL: base).url?.path == "/v1/entenda")
        let leitura = try Endpoint<LeituraDTO>.leitura("lei-de-acesso").makeRequest(baseURL: base)
        #expect(leitura.url?.path == "/v1/entenda/leituras/lei-de-acesso")
        #expect(leitura.httpMethod == "GET")
    }
}
