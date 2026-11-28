import Foundation

// DTOs da aba Explorar (`api.md` § Explorar). Item malformado de lista é pulado (a lista não quebra por um item).

/// Item das rotas `/v1/bancada` e `/v1/busca`: o resumo de pessoa mais `presenca_pct` (pode faltar).
public struct PessoaComPresencaDTO: Codable, Sendable, Hashable {
    public let id: String
    public let nome: String
    public let cargo: String
    public let partido: String
    public let uf: String
    public let iniciais: String
    public let presencaPct: Int?

    public init(id: String, nome: String, cargo: String, partido: String, uf: String, iniciais: String, presencaPct: Int?) {
        self.id = id
        self.nome = nome
        self.cargo = cargo
        self.partido = partido
        self.uf = uf
        self.iniciais = iniciais
        self.presencaPct = presencaPct
    }
}

/// `GET /v1/bancada?uf={UF}&casa={camara|senado}&cursor={c}`.
public struct BancadaDTO: Codable, Sendable, Hashable {
    public let uf: String
    public let casa: String
    public let total: Int
    public let itens: [PessoaComPresencaDTO]
    public let proximoCursor: String?
    /// Ausente na resposta vazia (UF sem bancada na fixture).
    public let atualizadoEm: Date?

    public init(uf: String, casa: String, total: Int, itens: [PessoaComPresencaDTO], proximoCursor: String?, atualizadoEm: Date?) {
        self.uf = uf
        self.casa = casa
        self.total = total
        self.itens = itens
        self.proximoCursor = proximoCursor
        self.atualizadoEm = atualizadoEm
    }

    private enum CodingKeys: String, CodingKey {
        case uf, casa, total, itens, proximoCursor, atualizadoEm
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uf = try container.decode(String.self, forKey: .uf)
        casa = try container.decode(String.self, forKey: .casa)
        itens = try container.decodeListaTolerante(PessoaComPresencaDTO.self, forKey: .itens)
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? itens.count
        proximoCursor = try container.decodeIfPresent(String.self, forKey: .proximoCursor)
        atualizadoEm = try container.decodeIfPresent(Date.self, forKey: .atualizadoEm)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uf, forKey: .uf)
        try container.encode(casa, forKey: .casa)
        try container.encode(total, forKey: .total)
        try container.encode(itens, forKey: .itens)
        try container.encode(proximoCursor, forKey: .proximoCursor)
        try container.encodeIfPresent(atualizadoEm, forKey: .atualizadoEm)
    }
}

/// `GET /v1/busca?q={termo}`: até 20 itens, sem paginação.
public struct BuscaDTO: Codable, Sendable, Hashable {
    public let termo: String
    public let itens: [PessoaComPresencaDTO]

    public init(termo: String, itens: [PessoaComPresencaDTO]) {
        self.termo = termo
        self.itens = itens
    }

    private enum CodingKeys: String, CodingKey {
        case termo, itens
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        termo = try container.decodeIfPresent(String.self, forKey: .termo) ?? ""
        itens = try container.decodeListaTolerante(PessoaComPresencaDTO.self, forKey: .itens)
    }
}
