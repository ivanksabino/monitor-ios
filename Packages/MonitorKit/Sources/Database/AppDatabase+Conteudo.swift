import Foundation
import GRDB

/// Tabela `conteudo` (migration `v8_conteudo`): conteúdo editorial (aba Entenda), uma linha por **rota** da API
/// (`/v1/entenda`, `/v1/entenda/leituras/{id}`). `json` guarda a resposta do contrato; `salvo_em` decide a validade
/// (7 dias, regra do repositório).
public struct ConteudoRecord: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "conteudo"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var rota: String
    public var json: String
    public var salvoEm: Date

    public init(rota: String, json: String, salvoEm: Date) {
        self.rota = rota
        self.json = json
        self.salvoEm = salvoEm
    }
}

// MARK: - conteudo

extension AppDatabase {
    /// Grava (ou substitui) o conteúdo da rota.
    public func salvarConteudo(_ conteudo: ConteudoRecord) async throws {
        try await writer.write { db in try conteudo.upsert(db) }
    }

    public func conteudo(rota: String) async throws -> ConteudoRecord? {
        try await writer.read { db in try ConteudoRecord.fetchOne(db, key: rota) }
    }

    /// Apaga o que foi salvo antes de `data` (conteúdo vencido). Devolve quantas linhas saíram.
    @discardableResult
    public func apagarConteudo(salvoAntesDe data: Date) async throws -> Int {
        try await writer.write { db in
            try ConteudoRecord.filter(Column("salvo_em") < data).deleteAll(db)
        }
    }
}
