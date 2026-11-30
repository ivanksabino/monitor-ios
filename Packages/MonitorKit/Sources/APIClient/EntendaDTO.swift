import Foundation

// DTOs da aba Entenda (`api.md` § Entenda). Conteúdo editorial: decodificação tolerante. Item malformado de lista
// é pulado, campo desconhecido é ignorado e o `tipo` do bloco fica como texto (o tipo desconhecido é descartado
// na tela, não aqui, para o cache guardar a resposta como veio).

/// `GET /v1/entenda`.
public struct EntendaDTO: Codable, Sendable, Hashable {
    /// Bloco rotulado de um poder (`tipo`: `faz|nao_faz|deve|voce_pode`; outro valor é tolerado).
    public struct BlocoDTO: Codable, Sendable, Hashable {
        public let tipo: String
        public let texto: String

        public init(tipo: String, texto: String) {
            self.tipo = tipo
            self.texto = texto
        }
    }

    public struct LinkDTO: Codable, Sendable, Hashable {
        public let destino: String
        public let texto: String

        public init(destino: String, texto: String) {
            self.destino = destino
            self.texto = texto
        }
    }

    public struct PoderDTO: Codable, Sendable, Hashable {
        public let poder: String
        public let nome: String
        public let quem: String
        public let existe: Bool
        public let blocos: [BlocoDTO]
        public let link: LinkDTO?

        public init(poder: String, nome: String, quem: String, existe: Bool, blocos: [BlocoDTO], link: LinkDTO?) {
            self.poder = poder
            self.nome = nome
            self.quem = quem
            self.existe = existe
            self.blocos = blocos
            self.link = link
        }

        private enum CodingKeys: String, CodingKey {
            case poder, nome, quem, existe, blocos, link
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            poder = try container.decode(String.self, forKey: .poder)
            nome = try container.decode(String.self, forKey: .nome)
            quem = try container.decodeIfPresent(String.self, forKey: .quem) ?? ""
            existe = try container.decodeIfPresent(Bool.self, forKey: .existe) ?? true
            blocos = try container.decodeListaTolerante(BlocoDTO.self, forKey: .blocos)
            // Link malformado some (o card continua).
            link = try? container.decodeIfPresent(LinkDTO.self, forKey: .link)
        }
    }

    public struct MitoDTO: Codable, Sendable, Hashable {
        public let pergunta: String
        public let resposta: String

        public init(pergunta: String, resposta: String) {
            self.pergunta = pergunta
            self.resposta = resposta
        }
    }

    public struct EsferaDTO: Codable, Sendable, Hashable {
        public let esfera: String
        public let onde: String?
        public let nota: String
        public let poderes: [PoderDTO]
        public let mito: MitoDTO?

        public init(esfera: String, onde: String?, nota: String, poderes: [PoderDTO], mito: MitoDTO?) {
            self.esfera = esfera
            self.onde = onde
            self.nota = nota
            self.poderes = poderes
            self.mito = mito
        }

        private enum CodingKeys: String, CodingKey {
            case esfera, onde, nota, poderes, mito
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            esfera = try container.decode(String.self, forKey: .esfera)
            onde = try container.decodeIfPresent(String.self, forKey: .onde)
            nota = try container.decodeIfPresent(String.self, forKey: .nota) ?? ""
            poderes = try container.decodeListaTolerante(PoderDTO.self, forKey: .poderes)
            mito = try? container.decodeIfPresent(MitoDTO.self, forKey: .mito)
        }
    }

    public struct LeituraResumoDTO: Codable, Sendable, Hashable {
        public let id: String
        public let titulo: String

        public init(id: String, titulo: String) {
            self.id = id
            self.titulo = titulo
        }
    }

    public let atualizadoEm: Date?
    public let esferas: [EsferaDTO]
    public let leituras: [LeituraResumoDTO]

    public init(atualizadoEm: Date?, esferas: [EsferaDTO], leituras: [LeituraResumoDTO]) {
        self.atualizadoEm = atualizadoEm
        self.esferas = esferas
        self.leituras = leituras
    }

    private enum CodingKeys: String, CodingKey {
        case atualizadoEm, esferas, leituras
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        atualizadoEm = try? container.decodeIfPresent(Date.self, forKey: .atualizadoEm)
        esferas = try container.decodeListaTolerante(EsferaDTO.self, forKey: .esferas)
        leituras = try container.decodeListaTolerante(LeituraResumoDTO.self, forKey: .leituras)
    }
}

/// `GET /v1/entenda/leituras/{id}`.
public struct LeituraDTO: Codable, Sendable, Hashable {
    /// `titulo` (h2), `item` (item de lista), `paragrafo`; outro tipo é tolerado aqui e descartado no mapeamento.
    public struct BlocoDTO: Codable, Sendable, Hashable {
        public let tipo: String
        public let texto: String

        public init(tipo: String, texto: String) {
            self.tipo = tipo
            self.texto = texto
        }
    }

    public struct FonteDTO: Codable, Sendable, Hashable {
        public let texto: String
        public let url: String?

        public init(texto: String, url: String?) {
            self.texto = texto
            self.url = url
        }
    }

    /// Pode faltar: quem chama sabe o id pela rota.
    public let id: String?
    public let titulo: String
    public let atualizadoEm: Date?
    public let blocos: [BlocoDTO]
    public let fontes: [FonteDTO]

    public init(id: String?, titulo: String, atualizadoEm: Date?, blocos: [BlocoDTO], fontes: [FonteDTO]) {
        self.id = id
        self.titulo = titulo
        self.atualizadoEm = atualizadoEm
        self.blocos = blocos
        self.fontes = fontes
    }

    private enum CodingKeys: String, CodingKey {
        case id, titulo, atualizadoEm, blocos, fontes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        titulo = try container.decode(String.self, forKey: .titulo)
        atualizadoEm = try? container.decodeIfPresent(Date.self, forKey: .atualizadoEm)
        blocos = try container.decodeListaTolerante(BlocoDTO.self, forKey: .blocos)
        fontes = try container.decodeListaTolerante(FonteDTO.self, forKey: .fontes)
    }
}

extension Endpoint where Response == EntendaDTO {
    /// `GET /v1/entenda` (conteúdo editorial; no futuro, um CMS).
    public static func entenda(cachePolicy: EndpointCachePolicy = .padrao) -> Self {
        Endpoint(path: "/v1/entenda", cachePolicy: cachePolicy)
    }
}

extension Endpoint where Response == LeituraDTO {
    /// `GET /v1/entenda/leituras/{id}`. Id inexistente → `404`.
    public static func leitura(_ id: String, cachePolicy: EndpointCachePolicy = .padrao) -> Self {
        Endpoint(path: "/v1/entenda/leituras/\(segmento(id))", cachePolicy: cachePolicy)
    }
}
