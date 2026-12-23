@testable import APIClient
import Foundation
import Network
import Testing
import TestSupport

/// `GET /v1/pessoas/{id}/dinheiro`: DTO contra as 4 fixtures do contrato, tolerância e a rota das fixtures
/// (padrão, `fixtures_dinheiro=vazio`, `parcial` e `falha_1`).
@Suite("Seção Dinheiro: DTO e fixtures")
struct DinheiroFixturesTests {
    private func decode(_ arquivo: String) throws -> DinheiroDTO {
        try JSONDecoder.api.decode(DinheiroDTO.self, from: ContractFixtures.data(named: arquivo))
    }

    @Test("As 4 fixtures decodificam", arguments: [
        "dinheiro_cam-1001.json", "dinheiro_cam-1002.json", "dinheiro_sen-2001.json", "dinheiro_cam-1001_vazio.json",
    ])
    func fixtures(arquivo: String) throws {
        let dto = try decode(arquivo)
        #expect(dto.ano == 2027)
        #expect(dto.fontes.count == 3)
    }

    @Test("cam-1001 campo a campo")
    func cam1001() throws {
        let dto = try decode("dinheiro_cam-1001.json")
        #expect(dto.pessoaId == "cam-1001")
        #expect(dto.casa == "camara")
        #expect(dto.cota?.totalCentavos == 11_234_018)
        #expect(dto.cota?.meses.count == 10)
        #expect(dto.cota?.meses[9] == .init(mes: "2027-10", centavos: 1_271_863, maiorItem: "Passagens aéreas",
                                           nota: "Notas de outubro ainda podem chegar nos próximos meses."))
        #expect(try #require(dto.cota).meses[1].nota == nil)
        #expect(dto.cota?.categorias.map(\.id) == ["passagens", "divulgacao", "combustivel", "escritorio", "alimentacao", "outros"])
        #expect(dto.cota?.fornecedores.count == 3)
        #expect(dto.cota?.notasTotal == 214)
        #expect(dto.cota?.notasUrl == "https://www.camara.leg.br")
        #expect(dto.emendas?.pagoPct == 37)
        #expect(dto.emendas?.empenhadasCentavos == 840_000_000)
        // Par estado + área: a mesma UF vem duas vezes; destino que não é estado vem sem UF (D-47).
        let emendas = try #require(dto.emendas)
        #expect(emendas.porDestino.map(\.uf) == ["PB", "PB", nil])
        #expect(emendas.porDestino.map(\.nome) == ["Paraíba", "Paraíba", "Vários estados"])
        #expect(emendas.porDestino.map(\.area) == ["saúde", "educação", "assistência social"])
        #expect(emendas.porDestino.map(\.pagasCentavos) == [240_000_000, 20_000_000, 10_000_000])
        #expect(emendas.outros?.destinos == 2)
        #expect(emendas.nota == nil)
        #expect(dto.patrimonio?.declaracoes.map(\.eleicao) == [2022, 2026])
        #expect(dto.patrimonio?.variacaoPct == 27)
        #expect(dto.fontes.map(\.frequencia) == ["diaria", "semanal", "por_eleicao"])
    }

    @Test("sen-2001: senado, 2 fornecedores, sem outros, com nota de reindicação e sem variação")
    func sen2001() throws {
        let dto = try decode("dinheiro_sen-2001.json")
        #expect(dto.casa == "senado")
        #expect(dto.cota?.fornecedores.count == 2)
        #expect(try #require(dto.emendas).outros == nil)
        #expect(dto.emendas?.nota == "Inclui 1 emenda reindicada, de autoria original de Carlos Menezes.")
        #expect(dto.patrimonio?.declaracoes.count == 1)
        #expect(try #require(dto.patrimonio).variacaoPct == nil)
    }

    @Test("Vazio: listas vazias, totais 0, notas_url nulo")
    func vazio() throws {
        let dto = try decode("dinheiro_cam-1001_vazio.json")
        #expect(dto.cota?.meses.isEmpty == true)
        #expect(try #require(dto.cota).notasUrl == nil)
        #expect(dto.emendas?.empenhadasCentavos == 0)
        #expect(try #require(dto.emendas).outros == nil)
        #expect(dto.patrimonio?.declaracoes.isEmpty == true)
    }

    @Test("Categoria com id desconhecido passa; campo extra é ignorado; item malformado é pulado")
    func tolerante() throws {
        let json = #"""
        {
          "pessoa_id": "cam-9", "ano": 2027, "casa": "assembleia", "campo_novo": {"x": 1},
          "cota": {
            "total_centavos": 100, "media_mensal_centavos": 100, "extra": true,
            "meses": [{"mes": "2027-01", "centavos": 100, "maior_item": null, "nota": null, "novo": 1}, {"mes": 3}],
            "categorias": [{"id": "pedagio_futuro", "nome": "Pedágio", "centavos": 100, "icone": "x"}],
            "fornecedores": [], "notas_total": 1, "notas_url": null
          },
          "emendas": {"empenhadas_centavos": 0, "pagas_centavos": 0, "pago_pct": 0, "por_destino": [], "outros": null},
          "patrimonio": {"declaracoes": [], "variacao_pct": null},
          "fontes": [],
          "atualizado_em": "2027-11-19T06:00:00-03:00"
        }
        """#
        let dto = try JSONDecoder.api.decode(DinheiroDTO.self, from: Data(json.utf8))
        #expect(dto.cota?.categorias.map(\.id) == ["pedagio_futuro"])
        #expect(dto.cota?.meses.count == 1)
        #expect(dto.casa == "assembleia")
    }

    @Test("Cache: codifica e decodifica de volta igual")
    func idaEVolta() throws {
        let dto = try decode("dinheiro_cam-1001.json")
        let volta = try JSONDecoder.api.decode(DinheiroDTO.self, from: JSONEncoder.api.encode(dto))
        #expect(volta == dto)
    }

    // MARK: - Bloco ausente e CPF (D-41, D-42)

    @Test("Parcial: sem emendas, só as fontes dos blocos presentes, CPF só na pessoa física; vai e volta do cache")
    func parcial() throws {
        let dto = try decode("dinheiro_cam-1001_parcial.json")
        #expect(dto.cota?.totalCentavos == 11_234_018)
        #expect(dto.emendas == nil)
        #expect(dto.patrimonio?.declaracoes.count == 2)
        #expect(dto.fontes.map(\.cobre) == ["cota", "patrimonio"])
        #expect(dto.cota?.fornecedores.map(\.cpf) == [nil, "111.222.333-00", nil])
        #expect(try JSONDecoder.api.decode(DinheiroDTO.self, from: JSONEncoder.api.encode(dto)) == dto)
    }

    @Test("Bloco ausente ou null decodifica como nil", arguments: ["", #""cota": null, "emendas": null, "patrimonio": null,"#])
    func blocosAusentes(blocos: String) throws {
        let json = #"{"pessoa_id": "cam-9", "ano": 2027, "casa": "camara", \#(blocos) "fontes": [], "atualizado_em": "2027-11-19T06:00:00-03:00"}"#
        let dto = try JSONDecoder.api.decode(DinheiroDTO.self, from: Data(json.utf8))
        #expect(dto.cota == nil)
        #expect(dto.emendas == nil)
        #expect(dto.patrimonio == nil)
    }

    // MARK: - Resolver

    private func get(_ path: String) -> URLRequest {
        var request = URLRequest(url: APIEnvironment.padrao.baseURL.appending(path: path))
        request.httpMethod = "GET"
        return request
    }

    private func corpo(_ resposta: FixtureResponse?) throws -> DinheiroDTO {
        let resposta = try #require(resposta)
        #expect(resposta.status == 200)
        return try JSONDecoder.api.decode(DinheiroDTO.self, from: try #require(resposta.body))
    }

    @Test("Rota padrão: dinheiro_{id}.json", arguments: ["cam-1001", "cam-1002", "sen-2001"])
    func rotaPadrao(id: String) throws {
        let resposta = APIFixtureResolver().response(for: get("/v1/pessoas/\(id)/dinheiro"), store: ContractFixtures.store)
        #expect(try corpo(resposta).pessoaId == id)
    }

    @Test("Pessoa sem fixture → nil (404 do contrato)")
    func semFixture() {
        #expect(APIFixtureResolver().response(for: get("/v1/pessoas/cam-9999/dinheiro"), store: ContractFixtures.store) == nil)
    }

    @Test("fixtures_dinheiro=vazio: usa _vazio quando existe, senão cai no normal")
    func variantesVazio() throws {
        let resolver = APIFixtureResolver(dinheiro: .vazio)
        let vazio = try corpo(resolver.response(for: get("/v1/pessoas/cam-1001/dinheiro"), store: ContractFixtures.store))
        #expect(vazio.cota?.meses.isEmpty == true)
        let normal = try corpo(resolver.response(for: get("/v1/pessoas/sen-2001/dinheiro"), store: ContractFixtures.store))
        #expect(normal.cota?.meses.count == 10)
    }

    @Test("fixtures_dinheiro=parcial: usa _parcial quando existe, senão cai no normal")
    func varianteParcial() throws {
        let resolver = APIFixtureResolver(dinheiro: .parcial)
        let parcial = try corpo(resolver.response(for: get("/v1/pessoas/cam-1001/dinheiro"), store: ContractFixtures.store))
        #expect(parcial.emendas == nil)
        let normal = try corpo(resolver.response(for: get("/v1/pessoas/sen-2001/dinheiro"), store: ContractFixtures.store))
        #expect(normal.emendas != nil)
    }

    @Test("fixtures_dinheiro=falha_1: só a primeira chamada da rota responde 503, sem repetição automática")
    func falhaUma() throws {
        let resolver = APIFixtureResolver(dinheiro: .falha1)
        // Outra rota não consome a falha.
        #expect(resolver.response(for: get("/v1/pessoas/cam-1002"), store: ContractFixtures.store)?.status == 200)
        let primeira = try #require(resolver.response(for: get("/v1/pessoas/cam-1002/dinheiro"), store: ContractFixtures.store))
        #expect(primeira.status == 503)
        #expect(primeira.headers["Retry-After"] == "3600")
        #expect(try corpo(resolver.response(for: get("/v1/pessoas/cam-1002/dinheiro"), store: ContractFixtures.store)).pessoaId == "cam-1002")
        #expect(try corpo(resolver.response(for: get("/v1/pessoas/cam-1001/dinheiro"), store: ContractFixtures.store)).pessoaId == "cam-1001")
    }

    @Test("Chave de Debug: valores do contrato; desconhecido ou ausente = padrão")
    func chaveDeDebug() {
        #expect(APIFixtureResolver.VarianteDinheiro(argumento: "vazio") == .vazio)
        #expect(APIFixtureResolver.VarianteDinheiro(argumento: "parcial") == .parcial)
        #expect(APIFixtureResolver.VarianteDinheiro(argumento: "falha_1") == .falha1)
        #expect(APIFixtureResolver.VarianteDinheiro(argumento: "xyz") == .padrao)
        #expect(APIFixtureResolver.VarianteDinheiro(argumento: nil) == .padrao)
    }

    @Test("falha_1 na pilha real (com RetryInterceptor): 1ª chamada lança 503, a 2ª traz os dados")
    func falhaUmaNaPilha() async throws {
        let configuration = FixtureConfiguration(
            resolver: APIFixtureResolver(dinheiro: .falha1),
            store: ContractFixtures.store,
            latency: 0...0,
            hosts: [APIEnvironment.padrao.baseURL.host()!]
        )
        var sessao: FixtureSession?
        let transport = URLSessionTransport { sessao = FixtureURLProtocol.register(configuration, in: $0) }
        let client = HTTPClient(
            baseURL: APIEnvironment.padrao.baseURL, transport: transport,
            interceptors: [RetryInterceptor(sleeper: RecordingSleeper())]
        )
        defer { sessao?.unregister() }

        await #expect(throws: NetworkError.self) {
            _ = try await client.send(.dinheiroDaPessoa("cam-1002"))
        }
        let dto = try await client.send(.dinheiroDaPessoa("cam-1002", cachePolicy: .ignorarCache))
        #expect(dto.cota?.totalCentavos == 9_876_543)
    }
}
