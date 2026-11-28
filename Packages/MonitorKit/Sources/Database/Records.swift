import Foundation
import GRDB

// Linhas das tabelas do cache. O Database não conhece o Domain: os registros são tipos simples
// (texto, número, data, JSON em texto), e o módulo Data converte entidade ↔ registro.
// Colunas em snake_case (`pessoa_id`), propriedades em camelCase.

/// Tabela `pessoa`: perfil completo. `dados` guarda o JSON do contrato (mandato, resumo, números).
public struct PessoaRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "pessoa"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var nome: String
    public var dados: String
    public var atualizadoEm: Date
    public var salvoEm: Date

    public init(id: String, nome: String, dados: String, atualizadoEm: Date, salvoEm: Date) {
        self.id = id
        self.nome = nome
        self.dados = dados
        self.atualizadoEm = atualizadoEm
        self.salvoEm = salvoEm
    }
}

/// Tabela `post`: post polimórfico. `tipo` em texto (inclusive desconhecido) e `blocos` em JSON.
public struct PostRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "post"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var pessoaId: String
    public var tipo: String
    public var publicadoEm: Date
    public var titulo: String
    public var corpo: String
    public var blocos: String
    public var temExplicacao: Bool
    public var salvoEm: Date

    public init(
        id: String, pessoaId: String, tipo: String, publicadoEm: Date, titulo: String,
        corpo: String, blocos: String, temExplicacao: Bool, salvoEm: Date
    ) {
        self.id = id
        self.pessoaId = pessoaId
        self.tipo = tipo
        self.publicadoEm = publicadoEm
        self.titulo = titulo
        self.corpo = corpo
        self.blocos = blocos
        self.temExplicacao = temExplicacao
        self.salvoEm = salvoEm
    }
}

/// Tabela `feed_pagina`: uma página salva de uma lista (`dono`, ex.: `pessoa:cam-1001`), na `ordem`
/// em que foi carregada, com o `cursor` que a pediu, o `proximoCursor` e os ids dos posts em ordem.
public struct FeedPaginaRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "feed_pagina"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var dono: String
    public var ordem: Int
    public var cursor: String?
    public var proximoCursor: String?
    /// Ids dos posts, em ordem (JSON).
    public var itens: [String]
    public var salvoEm: Date

    public init(dono: String, ordem: Int, cursor: String?, proximoCursor: String?, itens: [String], salvoEm: Date) {
        self.dono = dono
        self.ordem = ordem
        self.cursor = cursor
        self.proximoCursor = proximoCursor
        self.itens = itens
        self.salvoEm = salvoEm
    }
}

/// Tabela `seguido`: quem o usuário segue. Fica só no aparelho.
public struct SeguidoRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "seguido"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var pessoaId: String
    public var nome: String
    public var cargo: String
    public var partido: String
    public var uf: String
    public var iniciais: String
    public var seguidoEm: Date

    public init(
        pessoaId: String, nome: String, cargo: String, partido: String, uf: String, iniciais: String, seguidoEm: Date
    ) {
        self.pessoaId = pessoaId
        self.nome = nome
        self.cargo = cargo
        self.partido = partido
        self.uf = uf
        self.iniciais = iniciais
        self.seguidoEm = seguidoEm
    }
}

/// Tabela `fila_envio`: escrita que ainda não chegou ao servidor. Uma linha por (`tipo`, `alvoId`);
/// `payload` em JSON (o formato é de quem enfileira).
public struct FilaEnvioRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "fila_envio"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var tipo: String
    public var alvoId: String
    public var payload: String
    public var tentativas: Int
    public var criadoEm: Date

    public init(tipo: String, alvoId: String, payload: String, tentativas: Int, criadoEm: Date) {
        self.tipo = tipo
        self.alvoId = alvoId
        self.payload = payload
        self.tentativas = tentativas
        self.criadoEm = criadoEm
    }
}

/// Tabela `dinheiro`: seção Dinheiro do Perfil, uma linha por pessoa (ano corrente). `json` guarda o JSON do
/// contrato inteiro, como os `blocos` do post.
public struct DinheiroRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "dinheiro"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var pessoaId: String
    public var ano: Int
    public var json: String
    public var atualizadoEm: Date

    public init(pessoaId: String, ano: Int, json: String, atualizadoEm: Date) {
        self.pessoaId = pessoaId
        self.ano = ano
        self.json = json
        self.atualizadoEm = atualizadoEm
    }
}

/// Tabela `bancada`: uma página de `GET /v1/bancada` por (`uf`, `casa`, `ordem`). `itens` guarda o JSON dos itens
/// do contrato, em ordem; `total` é o tamanho da bancada inteira.
public struct BancadaPaginaRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "bancada"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var uf: String
    public var casa: String
    public var ordem: Int
    public var cursor: String?
    public var proximoCursor: String?
    public var total: Int
    public var itens: String
    public var atualizadoEm: Date?
    public var salvoEm: Date

    public init(
        uf: String, casa: String, ordem: Int, cursor: String?, proximoCursor: String?,
        total: Int, itens: String, atualizadoEm: Date?, salvoEm: Date
    ) {
        self.uf = uf
        self.casa = casa
        self.ordem = ordem
        self.cursor = cursor
        self.proximoCursor = proximoCursor
        self.total = total
        self.itens = itens
        self.atualizadoEm = atualizadoEm
        self.salvoEm = salvoEm
    }
}
