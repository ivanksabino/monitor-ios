@testable import Database
import Foundation
import GRDB
import Testing

@Suite("Banco SQLite: migrations")
struct AppDatabaseTests {
    @Test("Abre em memória e aplica as migrations numeradas, em ordem")
    func abreEMigra() throws {
        let database = try AppDatabase.inMemory()
        let esperadas = ["v0_fundacao", "v1_pessoa", "v2_post", "v3_feed_pagina", "v4_seguido", "v5_fila_envio", "v6_dinheiro", "v7_bancada", "v8_conteudo"]
        #expect(AppDatabase.migrations == esperadas)
        #expect(try database.appliedMigrations() == esperadas)
    }

    @Test("Migração incremental: banco parado em v4 ganha v5 e mantém os dados")
    func migracaoIncremental() async throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v4_seguido")
        try await queue.write { db in
            try db.execute(sql: "INSERT INTO metadados (chave, valor) VALUES ('seguidos_importados', 'sim')")
            try db.execute(sql: """
                INSERT INTO seguido (pessoa_id, nome, cargo, partido, uf, iniciais, seguido_em)
                VALUES ('cam-1001', 'Ana Ribeiro', 'deputada_federal', 'PEX', 'PB', 'AR', '2027-01-01 00:00:00')
                """)
        }
        #expect(try await queue.read { db in try db.tableExists("fila_envio") } == false)

        let database = try AppDatabase(queue)
        #expect(try database.appliedMigrations() == AppDatabase.migrations)
        #expect(try await database.metadado("seguidos_importados") == "sim")
        #expect(try await database.seguidos().map(\.pessoaId) == ["cam-1001"])
    }

    @Test("Migração incremental: banco parado em v3 ganha v4 e v5 e mantém o cache")
    func migracaoIncrementalDesdeV3() async throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v3_feed_pagina")
        try await queue.write { db in
            try db.execute(sql: "INSERT INTO metadados (chave, valor) VALUES ('versao', '3')")
        }
        let database = try AppDatabase(queue)
        #expect(try database.appliedMigrations() == AppDatabase.migrations)
        #expect(try await database.metadado("versao") == "3")
    }

    @Test("Banco em disco numa pasta com espaço no nome persiste entre aberturas (BUG-011)")
    func emDiscoComEspaco() async throws {
        let pasta = FileManager.default.temporaryDirectory
            .appending(path: "Application Support \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        do {
            let primeiro = try AppDatabase.onDisk(in: pasta)
            try await primeiro.writer.write { db in
                try db.execute(sql: "INSERT INTO metadados (chave, valor) VALUES ('seguidos_importados', 'sim')")
            }
        }
        #expect(FileManager.default.fileExists(atPath: pasta.appending(path: "monitor.sqlite").path(percentEncoded: false)))

        let reaberto = try AppDatabase.onDisk(in: pasta)
        #expect(try await reaberto.metadado("seguidos_importados") == "sim")
    }

    @Test("Tabelas do cache existem")
    func tabelas() throws {
        let database = try AppDatabase.inMemory()
        let tabelas = ["metadados", "pessoa", "post", "feed_pagina", "seguido", "fila_envio"]
        let existentes = try database.writer.read { db in try tabelas.filter { try db.tableExists($0) } }
        #expect(existentes == tabelas)
    }

    @Test("Chaves estrangeiras ligadas e metadados com upsert")
    func configuracao() async throws {
        let database = try AppDatabase.inMemory()
        #expect(try await database.writer.read { db in try Bool.fetchOne(db, sql: "PRAGMA foreign_keys") } == true)
        try await database.salvarMetadado("versao", valor: "1")
        try await database.salvarMetadado("versao", valor: "2")
        #expect(try await database.metadado("versao") == "2")
        #expect(try await database.metadado("nada") == nil)
    }
}

@Suite("Banco SQLite: consultas e observação")
struct ConsultasTests {
    private let data = Date(timeIntervalSince1970: 1_800_000_000)

    private func post(_ id: String, pessoa: String = "cam-1001") -> PostRecord {
        PostRecord(
            id: id, pessoaId: pessoa, tipo: "votou", publicadoEm: data, titulo: "T \(id)", corpo: "C",
            blocos: #"[{"tipo":"placar","sim":1,"nao":2,"abstencao":0}]"#, temExplicacao: false, salvoEm: data
        )
    }

    @Test("Pessoa: upsert e leitura")
    func pessoa() async throws {
        let database = try AppDatabase.inMemory()
        try await database.salvarPessoa(PessoaRecord(id: "a", nome: "Velho", dados: "{}", atualizadoEm: data, salvoEm: data))
        try await database.salvarPessoa(PessoaRecord(id: "a", nome: "Novo", dados: "{}", atualizadoEm: data, salvoEm: data))
        #expect(try await database.pessoa(id: "a")?.nome == "Novo")
        #expect(try await database.pessoa(id: "b") == nil)
    }

    @Test("Páginas: cursor + ordem; primeira página substitui; posts órfãos saem")
    func paginas() async throws {
        let database = try AppDatabase.inMemory()
        let dono = "pessoa:cam-1001"
        try await database.salvarPagina(dono: dono, cursor: nil, proximoCursor: "p2", posts: [post("1"), post("2")], salvoEm: data)
        try await database.salvarPagina(dono: dono, cursor: "p2", proximoCursor: "p3", posts: [post("3"), post("4")], salvoEm: data)
        try await database.salvarPagina(dono: dono, cursor: "p3", proximoCursor: nil, posts: [post("5")], salvoEm: data)

        var feed = try #require(try await database.feedSalvo(dono: dono))
        #expect(feed.posts.map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(feed.paginas == 3)
        #expect(feed.proximoCursor == nil)
        #expect(try await database.writer.read { db in try Int.fetchAll(db, sql: "SELECT ordem FROM feed_pagina ORDER BY ordem") } == [0, 1, 2])

        // Recarregar a página 2 joga fora as seguintes (ficaram velhas).
        try await database.salvarPagina(dono: dono, cursor: "p2", proximoCursor: "p3", posts: [post("3")], salvoEm: data)
        feed = try #require(try await database.feedSalvo(dono: dono))
        #expect(feed.posts.map(\.id) == ["1", "2", "3"])
        #expect(feed.proximoCursor == "p3")

        // Primeira página de novo: recomeça; posts que nenhuma página referencia são apagados.
        try await database.salvarPagina(dono: dono, cursor: nil, proximoCursor: "p2", posts: [post("9"), post("1")], salvoEm: data)
        feed = try #require(try await database.feedSalvo(dono: dono))
        #expect(feed.posts.map(\.id) == ["9", "1"])
        #expect(try await database.writer.read { db in try String.fetchAll(db, sql: "SELECT id FROM post ORDER BY id") } == ["1", "9"])
        #expect(try await database.feedSalvo(dono: "pessoa:outra") == nil)
    }

    @Test("Página que não se encaixa (resposta velha depois de um refresh) não é gravada")
    func paginaSemEncaixe() async throws {
        let database = try AppDatabase.inMemory()
        try await database.salvarPagina(dono: "d", cursor: nil, proximoCursor: "p2", posts: [post("1")], salvoEm: data)
        #expect(try await database.salvarPagina(dono: "d", cursor: "p3", proximoCursor: "p4", posts: [post("3")], salvoEm: data) == false)

        let feed = try #require(try await database.feedSalvo(dono: "d"))
        #expect(feed.posts.map(\.id) == ["1"])
        #expect(feed.proximoCursor == "p2")
        #expect(try await database.salvarPagina(dono: "vazio", cursor: "p2", proximoCursor: nil, posts: [post("2")], salvoEm: data) == false)
        #expect(try await database.feedSalvo(dono: "vazio") == nil)
    }

    @Test("Apagar cache (Você): esvazia conteúdo, bancada, perfil, posts e dinheiro; seguidos, fila e metadados ficam")
    func apagarCache() async throws {
        let database = try AppDatabase.inMemory()
        try await database.salvarPessoa(PessoaRecord(id: "a", nome: "Ana", dados: "{}", atualizadoEm: data, salvoEm: data))
        try await database.salvarPagina(dono: "pessoa:a", cursor: nil, proximoCursor: nil, posts: [post("1", pessoa: "a")], salvoEm: data)
        try await database.salvarDinheiro(DinheiroRecord(pessoaId: "a", ano: 2027, json: "{}", atualizadoEm: data))
        try await database.salvarConteudo(ConteudoRecord(rota: "/v1/entenda", json: "{}", salvoEm: data))
        _ = try await database.salvarPaginaBancada(BancadaPaginaRecord(
            uf: "PB", casa: "camara", ordem: 0, cursor: nil, proximoCursor: nil, total: 0, itens: "[]", atualizadoEm: nil, salvoEm: data
        ))
        let seguido = SeguidoRecord(pessoaId: "a", nome: "Ana", cargo: "deputada", partido: "PEX", uf: "PB", iniciais: "AR", seguidoEm: data)
        #expect(try await database.importarSeguidos([seguido], marca: "importado", valor: "1"))
        try await database.enfileirar(FilaEnvioRecord(tipo: "seguir", alvoId: "b", payload: "{}", tentativas: 0, criadoEm: data))

        try await database.apagarCache()

        for tabela in AppDatabase.tabelasDeCache {
            #expect(try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(tabela)") } == 0, "\(tabela)")
        }
        #expect(try await database.seguidos().map(\.pessoaId) == ["a"])
        #expect(try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM fila_envio") } == 1)
        #expect(try await database.metadado("importado") == "1")
    }

    @Test("Importação dos seguidos: tudo numa transação, uma vez só")
    func importarSeguidos() async throws {
        let database = try AppDatabase.inMemory()
        let registros = ["a", "b"].enumerated().map { posicao, id in
            SeguidoRecord(pessoaId: id, nome: id, cargo: "senadora", partido: "PEX", uf: "PB", iniciais: "XX", seguidoEm: data + Double(posicao))
        }
        #expect(try await database.importarSeguidos(registros, marca: "importado", valor: "1"))
        #expect(try await database.seguidos().map(\.pessoaId) == ["a", "b"])

        try await database.removerSeguido(pessoaId: "a")
        #expect(try await database.importarSeguidos(registros, marca: "importado", valor: "2") == false)
        #expect(try await database.seguidos().map(\.pessoaId) == ["b"])
        #expect(try await database.metadado("importado") == "1")
    }

    @Test("Post repetido entre páginas aparece uma vez só")
    func semRepetir() async throws {
        let database = try AppDatabase.inMemory()
        try await database.salvarPagina(dono: "d", cursor: nil, proximoCursor: "p2", posts: [post("1"), post("2")], salvoEm: data)
        try await database.salvarPagina(dono: "d", cursor: "p2", proximoCursor: nil, posts: [post("2"), post("3")], salvoEm: data)
        #expect(try await database.feedSalvo(dono: "d")?.posts.map(\.id) == ["1", "2", "3"])
    }

    @Test("Observação reativa dos posts: valor atual e cada gravação")
    func observarPosts() async throws {
        let database = try AppDatabase.inMemory()
        var iterador = database.observarPosts(dono: "d").makeAsyncIterator()
        #expect(try await iterador.next()?.isEmpty == true)

        try await database.salvarPagina(dono: "d", cursor: nil, proximoCursor: "p2", posts: [post("1")], salvoEm: data)
        #expect(try await iterador.next()?.map(\.id) == ["1"])

        try await database.salvarPagina(dono: "d", cursor: "p2", proximoCursor: nil, posts: [post("2")], salvoEm: data)
        #expect(try await iterador.next()?.map(\.id) == ["1", "2"])
    }

    @Test("Seguidos: ordem de quando seguiu, observação e seguir de novo mantém a data")
    func seguidos() async throws {
        let database = try AppDatabase.inMemory()
        func seguido(_ id: String, _ segundos: TimeInterval) -> SeguidoRecord {
            SeguidoRecord(pessoaId: id, nome: id, cargo: "senadora", partido: "PEX", uf: "PB", iniciais: "XX", seguidoEm: data + segundos)
        }
        var seguindo = database.observarSeguindo(pessoaId: "b").makeAsyncIterator()
        #expect(try await seguindo.next() == false)

        try await database.salvarSeguido(seguido("b", 2))
        try await database.salvarSeguido(seguido("a", 1))
        try await database.salvarSeguido(seguido("b", 99))
        #expect(try await seguindo.next() == true)
        #expect(try await database.seguidos().map(\.pessoaId) == ["a", "b"])
        #expect(try await database.seguidos().last?.seguidoEm == data + 2)

        try await database.removerSeguido(pessoaId: "b")
        #expect(try await seguindo.next() == false)
        #expect(try await database.estaSeguindo(pessoaId: "b") == false)
    }

    @Test("Fila de envio: uma linha por (tipo, alvo), em ordem de criação")
    func fila() async throws {
        let database = try AppDatabase.inMemory()
        try await database.enfileirar(FilaEnvioRecord(tipo: "seguir", alvoId: "b", payload: "{}", tentativas: 0, criadoEm: data + 2))
        try await database.enfileirar(FilaEnvioRecord(tipo: "seguir", alvoId: "a", payload: "{}", tentativas: 0, criadoEm: data + 1))
        try await database.enfileirar(FilaEnvioRecord(tipo: "seguir", alvoId: "b", payload: #"{"v":2}"#, tentativas: 3, criadoEm: data + 2))
        try await database.enfileirar(FilaEnvioRecord(tipo: "outro", alvoId: "a", payload: "{}", tentativas: 0, criadoEm: data))

        let fila = try await database.fila(tipo: "seguir")
        #expect(fila.map(\.alvoId) == ["a", "b"])
        #expect(fila.last?.tentativas == 3)
        #expect(fila.last?.payload == #"{"v":2}"#)

        try await database.removerDaFila(tipo: "seguir", alvoId: "a")
        #expect(try await database.fila(tipo: "seguir").map(\.alvoId) == ["b"])
        #expect(try await database.fila(tipo: "outro").count == 1)
    }
}
