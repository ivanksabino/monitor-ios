import Foundation
import GRDB

/// Banco SQLite do app (cache de pessoa, posts, páginas do feed, seguidos, fila de envio, dinheiro, bancada e
/// conteúdo editorial).
///
/// Migrations numeradas no `DatabaseMigrator` (`v0`, `v1`, ...). As consultas ficam nas extensões
/// `AppDatabase+<tabela>.swift` e as observações reativas (`ValueObservation`) saem como `AsyncThrowingStream`.
public final class AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    /// Abre (ou cria) o banco e aplica as migrations pendentes.
    public init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Banco em arquivo dentro de Application Support.
    /// - Parameter folder: pasta do arquivo (testes); `nil` = Application Support do app, criada se faltar.
    public static func onDisk(fileName: String = "monitor.sqlite", in folder: URL? = nil) throws -> AppDatabase {
        let folder = try folder ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        // `path()` devolve o caminho percent-encoded ("Application%20Support"), pasta que não existe:
        // o SQLite não abria e o app caía para o banco em memória em toda abertura (BUG-011).
        let path = folder.appending(path: fileName).path(percentEncoded: false)
        let pool = try DatabasePool(path: path, configuration: configuration)
        return try AppDatabase(pool)
    }

    /// Banco em memória (testes e previews).
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue(configuration: configuration))
    }

    private static var configuration: Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        return configuration
    }

    /// Migrations numeradas. Nunca editar uma migration publicada: criar a próxima.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = true
        #endif
        migrator.registerMigration("v0_fundacao") { db in
            try db.create(table: "metadados") { table in
                table.primaryKey("chave", .text)
                table.column("valor", .text).notNull()
            }
        }
        migrator.registerMigration("v1_pessoa") { db in
            try db.create(table: "pessoa") { table in
                table.primaryKey("id", .text)
                table.column("nome", .text).notNull()
                table.column("dados", .text).notNull()          // JSON do contrato
                table.column("atualizado_em", .datetime).notNull()
                table.column("salvo_em", .datetime).notNull()
            }
        }
        migrator.registerMigration("v2_post") { db in
            try db.create(table: "post") { table in
                table.primaryKey("id", .text)
                table.column("pessoa_id", .text).notNull().indexed()
                table.column("tipo", .text).notNull()           // inclusive tipo desconhecido
                table.column("publicado_em", .datetime).notNull()
                table.column("titulo", .text).notNull()
                table.column("corpo", .text).notNull()
                table.column("blocos", .jsonText).notNull()
                table.column("tem_explicacao", .boolean).notNull()
                table.column("salvo_em", .datetime).notNull()
            }
        }
        migrator.registerMigration("v3_feed_pagina") { db in
            try db.create(table: "feed_pagina") { table in
                table.column("dono", .text).notNull()
                table.column("ordem", .integer).notNull()
                table.column("cursor", .text)
                table.column("proximo_cursor", .text)
                table.column("itens", .jsonText).notNull()      // ids dos posts, em ordem
                table.column("salvo_em", .datetime).notNull()
                table.primaryKey(["dono", "ordem"])
            }
        }
        migrator.registerMigration("v4_seguido") { db in
            try db.create(table: "seguido") { table in
                table.primaryKey("pessoa_id", .text)
                table.column("nome", .text).notNull()
                table.column("cargo", .text).notNull()
                table.column("partido", .text).notNull()
                table.column("uf", .text).notNull()
                table.column("iniciais", .text).notNull()
                table.column("seguido_em", .datetime).notNull()
            }
        }
        migrator.registerMigration("v5_fila_envio") { db in
            try db.create(table: "fila_envio") { table in
                table.column("tipo", .text).notNull()
                table.column("alvo_id", .text).notNull()
                table.column("payload", .jsonText).notNull()
                table.column("tentativas", .integer).notNull().defaults(to: 0)
                table.column("criado_em", .datetime).notNull()
                table.primaryKey(["tipo", "alvo_id"])
            }
        }
        migrator.registerMigration("v6_dinheiro") { db in
            try db.create(table: "dinheiro") { table in
                table.primaryKey("pessoa_id", .text)
                table.column("ano", .integer).notNull()
                table.column("json", .jsonText).notNull()      // JSON do contrato (GET /v1/pessoas/{id}/dinheiro)
                table.column("atualizado_em", .datetime).notNull()
            }
        }
        migrator.registerMigration("v7_bancada") { db in
            // Bancada federal por UF e casa (aba Explorar), uma linha por página carregada, como `feed_pagina`.
            try db.create(table: "bancada") { table in
                table.column("uf", .text).notNull()
                table.column("casa", .text).notNull()
                table.column("ordem", .integer).notNull()
                table.column("cursor", .text)
                table.column("proximo_cursor", .text)
                table.column("total", .integer).notNull()
                table.column("itens", .jsonText).notNull()     // JSON do contrato (itens da página, em ordem)
                table.column("atualizado_em", .datetime)
                table.column("salvo_em", .datetime).notNull()
                table.primaryKey(["uf", "casa", "ordem"])
            }
        }
        migrator.registerMigration("v8_conteudo") { db in
            // Conteúdo editorial (aba Entenda), uma linha por rota da API; vale 7 dias a partir de `salvo_em`.
            try db.create(table: "conteudo") { table in
                table.primaryKey("rota", .text)
                table.column("json", .jsonText).notNull()      // resposta do contrato (GET /v1/entenda, /leituras/{id})
                table.column("salvo_em", .datetime).notNull().indexed()
            }
        }
        return migrator
    }

    /// Migrations já aplicadas (diagnóstico e teste).
    public func appliedMigrations() throws -> [String] {
        try writer.read { db in try Self.migrator.appliedMigrations(db) }
    }

    /// Todas as migrations registradas, em ordem.
    public static var migrations: [String] { migrator.migrations }
}
