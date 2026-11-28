import Foundation
import GRDB

// MARK: - Observação reativa

extension AppDatabase {
    /// `ValueObservation` como `AsyncThrowingStream`: emite o valor atual e um novo a cada gravação que
    /// muda o resultado (valores repetidos são filtrados). Termina quando quem observa cancela.
    func observar<Valor: Sendable & Equatable>(
        _ consulta: @escaping @Sendable (GRDB.Database) throws -> Valor
    ) -> AsyncThrowingStream<Valor, any Error> {
        let valores = ValueObservation.tracking(consulta).removeDuplicates().values(in: writer)
        return AsyncThrowingStream { continuation in
            let tarefa = Task {
                do {
                    for try await valor in valores { continuation.yield(valor) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in tarefa.cancel() }
        }
    }
}

// MARK: - pessoa

extension AppDatabase {
    public func salvarPessoa(_ pessoa: PessoaRecord) async throws {
        try await writer.write { db in try pessoa.upsert(db) }
    }

    public func pessoa(id: String) async throws -> PessoaRecord? {
        try await writer.read { db in try PessoaRecord.fetchOne(db, key: id) }
    }

    public func observarPessoa(id: String) -> AsyncThrowingStream<PessoaRecord?, any Error> {
        observar { db in try PessoaRecord.fetchOne(db, key: id) }
    }
}

// MARK: - dinheiro

extension AppDatabase {
    public func salvarDinheiro(_ dinheiro: DinheiroRecord) async throws {
        try await writer.write { db in try dinheiro.upsert(db) }
    }

    public func dinheiro(pessoaId: String) async throws -> DinheiroRecord? {
        try await writer.read { db in try DinheiroRecord.fetchOne(db, key: pessoaId) }
    }

    public func observarDinheiro(pessoaId: String) -> AsyncThrowingStream<DinheiroRecord?, any Error> {
        observar { db in try DinheiroRecord.fetchOne(db, key: pessoaId) }
    }
}

// MARK: - bancada

extension AppDatabase {
    /// Grava uma página da bancada de (`uf`, `casa`), com a mesma regra do `salvarPagina` dos posts:
    /// sem cursor (primeira página) recomeça a lista; com cursor, entra depois da página que aponta para ele e
    /// as seguintes saem. Página sem onde se encaixar (resposta velha depois de um refresh) **não é gravada**.
    /// - Returns: `false` se a página foi descartada.
    @discardableResult
    public func salvarPaginaBancada(_ pagina: BancadaPaginaRecord) async throws -> Bool {
        try await writer.write { db in
            let paginas = BancadaPaginaRecord.filter(Column("uf") == pagina.uf && Column("casa") == pagina.casa)
            var registro = pagina
            if let cursor = pagina.cursor {
                guard let anterior = try paginas.filter(Column("proximo_cursor") == cursor).fetchOne(db) else { return false }
                registro.ordem = anterior.ordem + 1
            } else {
                registro.ordem = 0
            }
            try paginas.filter(Column("ordem") >= registro.ordem).deleteAll(db)
            try registro.insert(db)
            return true
        }
    }

    /// Páginas salvas de (`uf`, `casa`), em ordem (vazio = nada salvo).
    public func bancadaSalva(uf: String, casa: String) async throws -> [BancadaPaginaRecord] {
        try await writer.read { db in
            try BancadaPaginaRecord
                .filter(Column("uf") == uf && Column("casa") == casa)
                .order(Column("ordem"))
                .fetchAll(db)
        }
    }
}

// MARK: - post + feed_pagina

/// Páginas salvas de uma lista, juntas: posts em ordem (sem repetir id) e o cursor da página seguinte.
public struct FeedSalvo: Sendable, Hashable {
    public let posts: [PostRecord]
    /// Cursor para pedir a página seguinte à última salva (`nil` = a última salva era o fim).
    public let proximoCursor: String?
    public let paginas: Int
}

extension AppDatabase {
    /// Grava uma página de `dono` e os posts dela, numa transação.
    ///
    /// - `cursor == nil` (primeira página): apaga as páginas salvas de `dono` e começa de novo na ordem 0.
    /// - Com cursor: entra logo depois da página cujo `proximo_cursor` é esse cursor, e as páginas seguintes
    ///   (agora velhas) saem. Se nenhuma página salva aponta para o cursor, a página não tem onde se encaixar
    ///   (resposta velha que chegou depois de um refresh) e **não é gravada**.
    ///
    /// Posts que nenhuma página referencia mais são apagados.
    /// - Returns: `false` se a página foi descartada por não ter onde se encaixar.
    @discardableResult
    public func salvarPagina(dono: String, cursor: String?, proximoCursor: String?, posts: [PostRecord], salvoEm: Date) async throws -> Bool {
        try await writer.write { db in
            let paginas = FeedPaginaRecord.filter(Column("dono") == dono)
            let ordem: Int
            if let cursor {
                guard let anterior = try paginas.filter(Column("proximo_cursor") == cursor).fetchOne(db) else { return false }
                ordem = anterior.ordem + 1
            } else {
                ordem = 0
            }
            try paginas.filter(Column("ordem") >= ordem).deleteAll(db)
            for post in posts { try post.upsert(db) }
            try FeedPaginaRecord(
                dono: dono, ordem: ordem, cursor: cursor, proximoCursor: proximoCursor,
                itens: posts.map(\.id), salvoEm: salvoEm
            ).insert(db)
            try db.execute(sql: """
                DELETE FROM post WHERE id NOT IN (
                    SELECT item.value FROM feed_pagina, json_each(feed_pagina.itens) AS item
                )
                """)
            return true
        }
    }

    public func feedSalvo(dono: String) async throws -> FeedSalvo? {
        try await writer.read { db in try Self.feed(dono: dono, db) }
    }

    /// Um post salvo, por id (de qualquer lista).
    public func post(id: String) async throws -> PostRecord? {
        try await writer.read { db in try PostRecord.fetchOne(db, key: id) }
    }

    public func observarPosts(dono: String) -> AsyncThrowingStream<[PostRecord], any Error> {
        observar { db in try Self.feed(dono: dono, db)?.posts ?? [] }
    }

    private static func feed(dono: String, _ db: GRDB.Database) throws -> FeedSalvo? {
        let paginas = try FeedPaginaRecord.filter(Column("dono") == dono).order(Column("ordem")).fetchAll(db)
        guard let ultima = paginas.last else { return nil }
        let ids = paginas.flatMap(\.itens)
        let porID = Dictionary(
            try PostRecord.fetchAll(db, keys: ids).map { ($0.id, $0) }, uniquingKeysWith: { primeiro, _ in primeiro }
        )
        var vistos = Set<String>()
        let posts = ids.compactMap { id in vistos.insert(id).inserted ? porID[id] : nil }
        return FeedSalvo(posts: posts, proximoCursor: ultima.proximoCursor, paginas: paginas.count)
    }
}

// MARK: - seguido

extension AppDatabase {
    public func salvarSeguido(_ seguido: SeguidoRecord) async throws {
        // Já seguida: mantém a linha (e a data) original.
        try await writer.write { db in try seguido.insert(db, onConflict: .ignore) }
    }

    public func removerSeguido(pessoaId: String) async throws {
        _ = try await writer.write { db in try SeguidoRecord.deleteOne(db, key: pessoaId) }
    }

    public func estaSeguindo(pessoaId: String) async throws -> Bool {
        try await writer.read { db in try SeguidoRecord.exists(db, key: pessoaId) }
    }

    public func seguidos() async throws -> [SeguidoRecord] {
        try await writer.read { db in try Self.seguidos(db) }
    }

    public func observarSeguidos() -> AsyncThrowingStream<[SeguidoRecord], any Error> {
        observar { db in try Self.seguidos(db) }
    }

    public func observarSeguindo(pessoaId: String) -> AsyncThrowingStream<Bool, any Error> {
        observar { db in try SeguidoRecord.exists(db, key: pessoaId) }
    }

    /// Importação única dos seguidos, numa transação: se `marca` já existe em `metadados`, não faz nada;
    /// senão grava todos os `seguidos` (quem já está no aparelho fica como está) e a `marca`.
    /// - Returns: `true` se importou agora.
    public func importarSeguidos(_ seguidos: [SeguidoRecord], marca: String, valor: String) async throws -> Bool {
        try await writer.write { db in
            let jaImportado = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM metadados WHERE chave = ?)", arguments: [marca]) ?? false
            if jaImportado { return false }
            for seguido in seguidos { try seguido.insert(db, onConflict: .ignore) }
            try db.execute(sql: "INSERT INTO metadados (chave, valor) VALUES (?, ?)", arguments: [marca, valor])
            return true
        }
    }

    private static func seguidos(_ db: GRDB.Database) throws -> [SeguidoRecord] {
        try SeguidoRecord.order(Column("seguido_em"), Column("pessoa_id")).fetchAll(db)
    }
}

// MARK: - fila_envio

extension AppDatabase {
    /// Insere ou substitui a entrada de (`tipo`, `alvoId`).
    public func enfileirar(_ envio: FilaEnvioRecord) async throws {
        try await writer.write { db in try envio.upsert(db) }
    }

    public func removerDaFila(tipo: String, alvoId: String) async throws {
        _ = try await writer.write { db in
            try FilaEnvioRecord.deleteOne(db, key: ["tipo": tipo, "alvo_id": alvoId])
        }
    }

    /// Entradas de um tipo, da mais antiga para a mais nova.
    public func fila(tipo: String) async throws -> [FilaEnvioRecord] {
        try await writer.read { db in
            try FilaEnvioRecord.filter(Column("tipo") == tipo).order(Column("criado_em"), Column("alvo_id")).fetchAll(db)
        }
    }
}

// MARK: - metadados

extension AppDatabase {
    public func metadado(_ chave: String) async throws -> String? {
        try await writer.read { db in
            try String.fetchOne(db, sql: "SELECT valor FROM metadados WHERE chave = ?", arguments: [chave])
        }
    }

    public func salvarMetadado(_ chave: String, valor: String) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "INSERT INTO metadados (chave, valor) VALUES (?, ?) ON CONFLICT(chave) DO UPDATE SET valor = excluded.valor",
                arguments: [chave, valor]
            )
        }
    }
}
