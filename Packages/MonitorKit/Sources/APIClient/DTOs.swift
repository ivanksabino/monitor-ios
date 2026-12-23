import Foundation

// DTOs do contrato `contracts/api.md`, no formato exato do JSON (chaves snake_case convertidas por
// `JSONDecoder.api`). Dinheiro em centavos (`Int`), datas ISO 8601 com fuso (`Date`), ids como `String`.
// O APIClient não conhece o Domain: o mapeamento DTO → entidade fica no módulo Data.
// São `Codable` porque o Data guarda o JSON deles no cache (coluna `dados` de `pessoa`, `blocos` de `post`).

/// Item de `GET /v1/seguindo` (e resumo de pessoa em listas).
public struct PessoaResumoDTO: Codable, Sendable, Hashable {
    public let id: String
    public let nome: String
    public let cargo: String
    public let partido: String
    public let uf: String
    public let iniciais: String

    public init(id: String, nome: String, cargo: String, partido: String, uf: String, iniciais: String) {
        self.id = id
        self.nome = nome
        self.cargo = cargo
        self.partido = partido
        self.uf = uf
        self.iniciais = iniciais
    }
}

/// `GET /v1/seguindo`.
public struct SeguindoDTO: Codable, Sendable, Hashable {
    public let itens: [PessoaResumoDTO]

    public init(itens: [PessoaResumoDTO]) {
        self.itens = itens
    }
}

/// `GET /v1/pessoas/{id}`.
///
/// D-39: `resumo`, `numeros`, `mandato.numero` e cada campo dentro de `resumo` e `numeros` podem faltar
/// (ausente = `null` = o servidor ainda não tem o dado; nunca é zero).
public struct PessoaDTO: Codable, Sendable, Hashable {
    public struct MandatoDTO: Codable, Sendable, Hashable {
        public let inicio: Int
        public let fim: Int
        public let numero: Int?
    }

    public struct ResumoDTO: Codable, Sendable, Hashable {
        public let ano: Int?
        public let presencaPct: Int?
        public let projetosApresentados: Int?
        public let cotaCentavos: Int?
        public let emendasEmpenhadasCentavos: Int?
    }

    public struct PatrimonioDTO: Codable, Sendable, Hashable {
        public let ano: Int?
        public let centavos: Int?
    }

    public struct NumerosDTO: Codable, Sendable, Hashable {
        public let presencaUltimas: [Bool]?
        public let cotaCentavos: Int?
        public let emendasPagasCentavos: Int?
        public let emendasEmpenhadasCentavos: Int?
        public let patrimonioTse: PatrimonioDTO?
        public let votouComPartidoPct: Int?
        public let fontes: [String]?
    }

    public let id: String
    public let nome: String
    public let cargo: String
    public let partido: String
    public let uf: String
    public let iniciais: String
    public let emExercicio: Bool
    public let mandato: MandatoDTO
    public let resumo: ResumoDTO?
    public let numeros: NumerosDTO?
    public let atualizadoEm: Date
}

/// Bloco de um post. Tipo desconhecido (ou bloco conhecido malformado) vira `.desconhecido` em vez de
/// derrubar a decodificação; o Data descarta esses blocos. Só o `tipo` sobrevive: os outros campos do
/// bloco desconhecido se perdem (inclusive no cache, que grava `{"tipo": ...}`).
public enum BlocoDTO: Codable, Sendable, Hashable {
    case placar(sim: Int, nao: Int, abstencao: Int)
    case valorDestaque(centavos: Int, rotulo: String)
    case fonte(texto: String, url: String?)
    case desconhecido(tipo: String)

    private enum CodingKeys: String, CodingKey {
        case tipo, sim, nao, abstencao, centavos, rotulo, texto, url
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tipo = (try? container.decode(String.self, forKey: .tipo)) ?? ""
        do {
            switch tipo {
            case "placar":
                self = .placar(
                    sim: try container.decode(Int.self, forKey: .sim),
                    nao: try container.decode(Int.self, forKey: .nao),
                    abstencao: try container.decodeIfPresent(Int.self, forKey: .abstencao) ?? 0
                )
            case "valor_destaque":
                self = .valorDestaque(
                    centavos: try container.decode(Int.self, forKey: .centavos),
                    rotulo: try container.decode(String.self, forKey: .rotulo)
                )
            case "fonte":
                self = .fonte(
                    texto: try container.decode(String.self, forKey: .texto),
                    url: try container.decodeIfPresent(String.self, forKey: .url)
                )
            default:
                self = .desconhecido(tipo: tipo)
            }
        } catch {
            self = .desconhecido(tipo: tipo)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .placar(let sim, let nao, let abstencao):
            try container.encode("placar", forKey: .tipo)
            try container.encode(sim, forKey: .sim)
            try container.encode(nao, forKey: .nao)
            try container.encode(abstencao, forKey: .abstencao)
        case .valorDestaque(let centavos, let rotulo):
            try container.encode("valor_destaque", forKey: .tipo)
            try container.encode(centavos, forKey: .centavos)
            try container.encode(rotulo, forKey: .rotulo)
        case .fonte(let texto, let url):
            try container.encode("fonte", forKey: .tipo)
            try container.encode(texto, forKey: .texto)
            try container.encodeIfPresent(url, forKey: .url)
        case .desconhecido(let tipo):
            try container.encode(tipo, forKey: .tipo)
        }
    }
}

/// Post da linha do tempo. `tipo` fica como texto: tipo desconhecido é tolerado (card genérico).
public struct PostDTO: Codable, Sendable, Hashable {
    public let id: String
    public let tipo: String
    public let pessoaId: String
    public let publicadoEm: Date
    public let titulo: String
    public let corpo: String
    public let blocos: [BlocoDTO]
    public let temExplicacao: Bool

    public init(
        id: String, tipo: String, pessoaId: String, publicadoEm: Date,
        titulo: String, corpo: String, blocos: [BlocoDTO], temExplicacao: Bool
    ) {
        self.id = id
        self.tipo = tipo
        self.pessoaId = pessoaId
        self.publicadoEm = publicadoEm
        self.titulo = titulo
        self.corpo = corpo
        self.blocos = blocos
        self.temExplicacao = temExplicacao
    }

    private enum CodingKeys: String, CodingKey {
        case id, tipo, pessoaId, publicadoEm, titulo, corpo, blocos, temExplicacao
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        tipo = try container.decode(String.self, forKey: .tipo)
        pessoaId = try container.decode(String.self, forKey: .pessoaId)
        publicadoEm = try container.decode(Date.self, forKey: .publicadoEm)
        titulo = try container.decode(String.self, forKey: .titulo)
        corpo = try container.decodeIfPresent(String.self, forKey: .corpo) ?? ""
        blocos = try container.decodeIfPresent([BlocoDTO].self, forKey: .blocos) ?? []
        temExplicacao = try container.decodeIfPresent(Bool.self, forKey: .temExplicacao) ?? false
    }
}

/// `GET /v1/pessoas/{id}/posts`. Um post malformado é pulado (a lista não quebra por um item).
public struct PaginaPostsDTO: Codable, Sendable, Hashable {
    public let itens: [PostDTO]
    public let proximoCursor: String?
    /// Quantos itens da resposta não puderam ser lidos (diagnóstico).
    public let itensDescartados: Int

    public init(itens: [PostDTO], proximoCursor: String?) {
        self.itens = itens
        self.proximoCursor = proximoCursor
        itensDescartados = 0
    }

    private enum CodingKeys: String, CodingKey {
        case itens, proximoCursor
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lidos = try container.decode([Tolerante<PostDTO>].self, forKey: .itens)
        itens = lidos.compactMap(\.valor)
        itensDescartados = lidos.count - itens.count
        proximoCursor = try container.decodeIfPresent(String.self, forKey: .proximoCursor)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(itens, forKey: .itens)
        try container.encode(proximoCursor, forKey: .proximoCursor)
    }
}

/// Decodifica um elemento sem derrubar o array em volta.
private struct Tolerante<Valor: Decodable>: Decodable {
    let valor: Valor?

    init(from decoder: any Decoder) throws {
        valor = try? Valor(from: decoder)
    }
}

extension JSONEncoder {
    /// Codificador simétrico ao `JSONDecoder.api` (snake_case, ISO 8601), usado para guardar DTOs no cache.
    public static var api: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}
