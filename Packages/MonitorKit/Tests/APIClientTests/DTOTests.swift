import APIClient
import Foundation
import Testing
import TestSupport

/// Os DTOs decodificam as fixtures reais de `contracts/fixtures` (as mesmas do Android).
@Suite("DTOs do api.md contra as fixtures")
struct DTOTests {
    private static let pessoas = ["cam-1001", "cam-1002", "sen-2001"]
    private static let paginas = pessoas.flatMap { id in ["p1", "p2", "p3"].map { "posts_\(id)_\($0).json" } }

    private func decode<T: Decodable>(_ tipo: T.Type, _ arquivo: String) throws -> T {
        try JSONDecoder.api.decode(tipo, from: ContractFixtures.data(named: arquivo))
    }

    @Test("GET /v1/seguindo")
    func seguindo() throws {
        let dto = try decode(SeguindoDTO.self, "seguindo.json")
        #expect(dto.itens.map(\.id) == ["cam-1001", "cam-1002", "sen-2001"])
        #expect(dto.itens[2] == PessoaResumoDTO(id: "sen-2001", nome: "Lúcia Farias", cargo: "senadora", partido: "PEX", uf: "PB", iniciais: "LF"))
    }

    @Test("GET /v1/pessoas/{id}: centavos inteiros e data ISO 8601 com fuso", arguments: pessoas)
    func pessoa(id: String) throws {
        let dto = try decode(PessoaDTO.self, "pessoa_\(id).json")
        #expect(dto.id == id)
        #expect(dto.numeros?.presencaUltimas?.count == 20)
        #expect(dto.numeros?.fontes?.isEmpty == false)
    }

    @Test("Pessoa cam-1001 campo a campo")
    func pessoaCampoACampo() throws {
        let dto = try decode(PessoaDTO.self, "pessoa_cam-1001.json")
        #expect(dto.cargo == "deputada_federal")
        #expect(dto.emExercicio)
        #expect([dto.mandato.inicio, dto.mandato.fim, dto.mandato.numero] as [Int?] == [2027, 2031, 1])
        #expect(dto.resumo?.cotaCentavos == 11_234_018)
        #expect(dto.resumo?.emendasEmpenhadasCentavos == 840_000_000)
        #expect(dto.numeros?.patrimonioTse?.centavos == 124_000_000)
        #expect(dto.numeros?.votouComPartidoPct == 94)
        // 2027-03-12T18:40:00-03:00 = 21:40 UTC
        #expect(dto.atualizadoEm == Date(timeIntervalSince1970: 1_804_887_600))
    }

    // MARK: Números que podem faltar (D-39)

    private func pessoa(_ campos: String, numeroDoMandato: String = "") throws -> PessoaDTO {
        try JSONDecoder.api.decode(PessoaDTO.self, from: Data("""
        {"id":"x","nome":"X","cargo":"senador","partido":"PEX","uf":"PB","iniciais":"X","em_exercicio":true,
         "mandato":{"inicio":2027,"fim":2035\(numeroDoMandato)}\(campos),"atualizado_em":"2027-03-12T18:40:00-03:00"}
        """.utf8))
    }

    @Test("D-39: sem resumo, numeros e mandato.numero (ausentes ou null) a pessoa decodifica", arguments: [
        ("", ""), (#","resumo":null,"numeros":null"#, #","numero":null"#),
    ])
    func pessoaSemNumeros(campos: String, numero: String) throws {
        let dto = try pessoa(campos, numeroDoMandato: numero)
        #expect(dto.resumo == nil)
        #expect(dto.numeros == nil)
        #expect(dto.mandato.numero == nil)
        #expect(dto.mandato.inicio == 2027)
    }

    @Test("D-39: campos de dentro faltam um a um; zero continua zero")
    func pessoaComParte() throws {
        let dto = try pessoa(#","resumo":{"presenca_pct":0,"cota_centavos":null},"numeros":{"emendas_pagas_centavos":0,"patrimonio_tse":{"ano":2026}}"#)
        let resumo = try #require(dto.resumo)
        #expect(resumo.presencaPct == 0)
        #expect(resumo.ano == nil && resumo.projetosApresentados == nil && resumo.cotaCentavos == nil && resumo.emendasEmpenhadasCentavos == nil)
        let numeros = try #require(dto.numeros)
        #expect(numeros.emendasPagasCentavos == 0)
        #expect(numeros.patrimonioTse?.ano == 2026 && numeros.patrimonioTse?.centavos == nil)
        #expect(numeros.presencaUltimas == nil && numeros.cotaCentavos == nil && numeros.votouComPartidoPct == nil && numeros.fontes == nil)
    }

    @Test("D-39: tipo errado continua sendo erro, não ausência")
    func pessoaTipoErrado() {
        #expect(throws: DecodingError.self) { try pessoa(#","resumo":{"presenca_pct":"92"}"#) }
    }

    @Test("Toda página de posts decodifica sem descartar itens", arguments: paginas)
    func paginaDePosts(arquivo: String) throws {
        let dto = try decode(PaginaPostsDTO.self, arquivo)
        #expect(dto.itens.count == 4)
        #expect(dto.itensDescartados == 0)
        #expect((dto.proximoCursor == nil) == arquivo.hasSuffix("_p3.json"))
    }

    @Test("Tipo de post desconhecido (enquete_futura) passa como texto")
    func tipoDesconhecido() throws {
        let dto = try decode(PaginaPostsDTO.self, "posts_cam-1001_p2.json")
        let post = try #require(dto.itens.first { $0.id == "post-cam-1001-08" })
        #expect(post.tipo == "enquete_futura")
        #expect(post.blocos == [.fonte(texto: "Câmara dos Deputados", url: "https://www.camara.leg.br")])
    }

    @Test("Bloco desconhecido vira .desconhecido sem derrubar o post")
    func blocoDesconhecido() throws {
        let dto = try decode(PaginaPostsDTO.self, "posts_cam-1001_p1.json")
        let post = try #require(dto.itens.first { $0.id == "post-cam-1001-04" })
        #expect(post.blocos == [
            .fonte(texto: "Câmara dos Deputados", url: "https://www.camara.leg.br"),
            .desconhecido(tipo: "bloco_desconhecido_teste"),
        ])
    }

    @Test("Blocos conhecidos: placar e valor em destaque em centavos")
    func blocosConhecidos() throws {
        let dto = try decode(PaginaPostsDTO.self, "posts_cam-1001_p1.json")
        #expect(dto.itens[1].blocos.first == .placar(sim: 312, nao: 140, abstencao: 0))
        #expect(dto.itens[2].blocos.first == .valorDestaque(centavos: 3_842_000, rotulo: "gasto"))
    }

    @Test("Bloco conhecido malformado é tolerado como desconhecido")
    func blocoMalformado() throws {
        let json = #"[{"tipo":"placar","sim":"muitos"},{"x":1},{"tipo":"fonte","texto":"TSE"}]"#
        let blocos = try JSONDecoder.api.decode([BlocoDTO].self, from: Data(json.utf8))
        #expect(blocos == [.desconhecido(tipo: "placar"), .desconhecido(tipo: ""), .fonte(texto: "TSE", url: nil)])
    }

    @Test("Post malformado é pulado; o resto da página chega")
    func postMalformado() throws {
        let json = """
        {"itens":[
          {"id":"a","tipo":"votou","pessoa_id":"p","publicado_em":"2027-03-01T10:00:00-03:00","titulo":"ok","corpo":"c","blocos":[],"tem_explicacao":false},
          {"id":"b","tipo":"votou","pessoa_id":"p","publicado_em":"ontem","titulo":"data ruim"},
          {"id":"c","tipo":"novo","pessoa_id":"p","publicado_em":"2027-03-01T10:00:00Z","titulo":"sem corpo nem blocos"}
        ],"proximo_cursor":null}
        """
        let dto = try JSONDecoder.api.decode(PaginaPostsDTO.self, from: Data(json.utf8))
        #expect(dto.itens.map(\.id) == ["a", "c"])
        #expect(dto.itensDescartados == 1)
        #expect(dto.itens[1].corpo.isEmpty)
        #expect(dto.itens[1].blocos.isEmpty)
        #expect(dto.proximoCursor == nil)
    }

    @Test("DTO volta igual depois de codificar para o cache")
    func idaEVolta() throws {
        let pessoa = try decode(PessoaDTO.self, "pessoa_sen-2001.json")
        let pagina = try decode(PaginaPostsDTO.self, "posts_cam-1001_p1.json")
        #expect(try JSONDecoder.api.decode(PessoaDTO.self, from: JSONEncoder.api.encode(pessoa)) == pessoa)
        #expect(try JSONDecoder.api.decode(PaginaPostsDTO.self, from: JSONEncoder.api.encode(pagina)) == pagina)
    }
}

@Suite("Endpoints do api.md")
struct EndpointsTests {
    private let base = URL(string: "https://api.monitorcidadao.invalid")!

    @Test("Posts: sem cursor = primeira página em alta; com cursor = utilidade")
    func posts() throws {
        let primeira = try Endpoint.postsDaPessoa("cam-1001", cursor: nil).makeRequest(baseURL: base)
        #expect(primeira.url?.absoluteString == "https://api.monitorcidadao.invalid/v1/pessoas/cam-1001/posts")
        #expect(Endpoint.postsDaPessoa("cam-1001", cursor: nil).priority == .alta)

        let segunda = Endpoint.postsDaPessoa("cam-1001", cursor: "p2", cachePolicy: .ignorarCache)
        #expect(try segunda.makeRequest(baseURL: base).url?.absoluteString == "https://api.monitorcidadao.invalid/v1/pessoas/cam-1001/posts?cursor=p2")
        #expect(segunda.priority == .utilidade)
        #expect(segunda.cachePolicy == .ignorarCache)
    }

    @Test("Pessoa, seguindo, seguir e deixar de seguir")
    func demais() throws {
        #expect(try Endpoint.pessoa("cam-1001").makeRequest(baseURL: base).url?.path() == "/v1/pessoas/cam-1001")
        #expect(try Endpoint.seguindo.makeRequest(baseURL: base).url?.path() == "/v1/seguindo")

        let seguir = try Endpoint.seguir("cam-1001").makeRequest(baseURL: base)
        #expect(seguir.httpMethod == "POST")
        #expect(seguir.url?.path() == "/v1/seguindo/cam-1001")
        let deixar = try Endpoint.deixarDeSeguir("cam-1001").makeRequest(baseURL: base)
        #expect(deixar.httpMethod == "DELETE")
        #expect(deixar.url?.path() == "/v1/seguindo/cam-1001")
    }

    @Test("Id opaco com '/' (e outros caracteres) vira um segmento só")
    func idOpacoCodificado() throws {
        let pessoa = try Endpoint.pessoa("a/b c%").makeRequest(baseURL: base)
        #expect(pessoa.url?.absoluteString == "https://api.monitorcidadao.invalid/v1/pessoas/a%2Fb%20c%25")
        let posts = try Endpoint.postsDaPessoa("a/b", cursor: "p/2").makeRequest(baseURL: base)
        #expect(posts.url?.absoluteString == "https://api.monitorcidadao.invalid/v1/pessoas/a%2Fb/posts?cursor=p/2")
        #expect(try Endpoint.seguir("x/../y").makeRequest(baseURL: base).url?.path(percentEncoded: true) == "/v1/seguindo/x%2F..%2Fy")
    }
}
