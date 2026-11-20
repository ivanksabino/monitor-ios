import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Synchronization
import Testing
import TestSupport

/// Repositórios concretos sobre a pilha de rede real servindo as fixtures e um SQLite em memória.
@Suite("Repositórios: cache + rede")
struct RepositoriosTests {
    // MARK: Pessoa

    @Test("Pessoa: serve o cache e revalida na rede; a observação vê as duas versões")
    func pessoaServeCacheERevalida() async throws {
        let ambiente = try AmbienteDeTeste()
        var velha = try PessoaRecord(dto: Fixture.pessoaDTO("cam-1001"), salvoEm: .distantPast)
        velha.dados = velha.dados.replacingOccurrences(of: "Ana Ribeiro", with: "Ana Ribeiro (salva)")
        try await ambiente.database.salvarPessoa(velha)
        let repo = DefaultPessoaRepository(client: ambiente.client, database: ambiente.database)

        var observacao = repo.observarPessoa("cam-1001").makeAsyncIterator()
        #expect(await observacao.next()??.nome == "Ana Ribeiro (salva)")
        #expect(await repo.pessoaSalva("cam-1001")?.nome == "Ana Ribeiro (salva)")

        let nova = try await repo.revalidarPessoa("cam-1001", politica: .padrao)
        #expect(nova.nome == "Ana Ribeiro")
        #expect(await observacao.next()??.nome == "Ana Ribeiro")
        #expect(await repo.pessoaSalva("cam-1001") == nova)
    }

    @Test("Pessoa: rede fora (503) não apaga o cache")
    func pessoaRedeFora() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPessoaRepository(client: ambiente.client, database: ambiente.database)
        let salva = try await repo.revalidarPessoa("cam-1002", politica: .padrao)

        ambiente.falhar(true)
        await #expect(throws: AppError.servidorIndisponivel) {
            try await repo.revalidarPessoa("cam-1002", politica: .ignorarCache)
        }
        #expect(await repo.pessoaSalva("cam-1002") == salva)
    }

    @Test("Pessoa inexistente: naoEncontrado")
    func pessoaInexistente() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPessoaRepository(client: ambiente.client, database: ambiente.database)
        await #expect(throws: AppError.naoEncontrado) { try await repo.revalidarPessoa("nao-existe", politica: .padrao) }
        #expect(await repo.pessoaSalva("nao-existe") == nil)
    }

    @Test("ObterPerfil ponta a ponta: cache, depois rede; com a rede fora, 'Mostrando dados salvos'")
    func obterPerfil() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPessoaRepository(client: ambiente.client, database: ambiente.database)
        let obterPerfil = ObterPerfil(repository: repo)

        let primeira = await obterPerfil("sen-2001").primeiros(5)
        #expect(primeira.map(\.origem) == [nil, .rede])
        #expect(primeira.last?.pessoa?.cargo == .senadora)

        ambiente.falhar(true)
        let offline = await obterPerfil("sen-2001").primeiros(5)
        #expect(offline.map(\.origem) == [.cache, .cache])
        #expect(offline.last?.mostrandoDadosSalvos == true)
        #expect(offline.last?.erro == .servidorIndisponivel)
    }

    // MARK: Posts

    @Test("Posts: páginas vão para feed_pagina; a primeira de novo recomeça a lista salva")
    func postsCache() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPostsRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.postsSalvos(de: "cam-1001") == nil)

        let p1 = try await repo.buscarPosts(de: "cam-1001", cursor: nil, politica: .padrao)
        let p2 = try await repo.buscarPosts(de: "cam-1001", cursor: p1.proximoCursor, politica: .padrao)
        let p3 = try await repo.buscarPosts(de: "cam-1001", cursor: p2.proximoCursor, politica: .padrao)
        #expect(p3.ehUltima)

        let tudo = try #require(await repo.postsSalvos(de: "cam-1001"))
        #expect(tudo.itens == p1.itens + p2.itens + p3.itens)
        #expect(tudo.proximoCursor == nil)
        #expect(tudo.itens.contains { $0.tipo == .desconhecido("enquete_futura") })   // tipo desconhecido sobrevive ao cache

        _ = try await repo.buscarPosts(de: "cam-1001", cursor: nil, politica: .ignorarCache)
        let recomeco = try #require(await repo.postsSalvos(de: "cam-1001"))
        #expect(recomeco.itens == p1.itens)
        #expect(recomeco.proximoCursor == "p2")
        #expect(await repo.postsSalvos(de: "cam-1002") == nil)
    }

    @Test("Posts: um post salvo é lido pelo id; fora do cache é nil")
    func postSalvoPorID() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPostsRepository(client: ambiente.client, database: ambiente.database)
        let primeira = try await repo.buscarPosts(de: "cam-1001", cursor: nil, politica: .padrao)
        let alvo = try #require(primeira.itens.first)
        #expect(await repo.postSalvo(alvo.id) == alvo)
        #expect(await repo.postSalvo("post-nao-existe") == nil)
    }

    @Test("Posts: observação reativa acompanha as páginas gravadas")
    func postsObservacao() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPostsRepository(client: ambiente.client, database: ambiente.database)
        var observacao = repo.observarPosts(de: "cam-1001").makeAsyncIterator()
        #expect(await observacao.next()?.isEmpty == true)

        _ = try await repo.buscarPosts(de: "cam-1001", cursor: nil, politica: .padrao)
        #expect(await observacao.next()?.count == 4)
        _ = try await repo.buscarPosts(de: "cam-1001", cursor: "p2", politica: .padrao)
        #expect(await observacao.next()?.count == 8)
    }

    @MainActor
    @Test("Paginator + repositório: outra abertura mostra o cache e revalida; offline mantém o salvo")
    func paginatorComRepositorio() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultPostsRepository(client: ambiente.client, database: ambiente.database)

        let primeira = CursorPaginator(source: .posts(de: "cam-1002", repository: repo))
        await primeira.loadFirst()
        await primeira.loadNextIfNeeded(atual: primeira.state.itens[3].id)
        #expect(primeira.state.itens.count == 8)

        ambiente.falhar(true)
        let segunda = CursorPaginator(source: .posts(de: "cam-1002", repository: repo))
        await segunda.loadFirst()
        #expect(segunda.state.itens == primeira.state.itens)
        #expect(segunda.state.doCache)
        #expect(segunda.state.erroRevalidacao == .servidorIndisponivel)

        ambiente.falhar(false)
        await segunda.retry()
        #expect(segunda.state.itens == Array(primeira.state.itens.prefix(4)))
        #expect(!segunda.state.doCache)
        #expect(segunda.state.status == .ocioso)
    }

    // MARK: Seguindo

    @Test("SeguirPessoa otimista com falha 503: o aparelho mostra 'seguindo' e volta atrás")
    func seguirComFalha503() async throws {
        let transporte = ControllableTransport()
        let database = try AppDatabase.inMemory()
        let client = HTTPClient(baseURL: APIEnvironment.padrao.baseURL, transport: transporte)
        let repo = DefaultSeguindoRepository(client: client, database: database)
        let seguir = SeguirPessoa(repository: repo)
        let ana = try PessoaResumo(dto: PessoaResumoDTO(id: "cam-1001", nome: "Ana Ribeiro", cargo: "deputada_federal", partido: "PEX", uf: "PB", iniciais: "AR"))

        var observacao = repo.observarSeguindo(ana.id).makeAsyncIterator()
        #expect(await observacao.next() == false)

        let envio = Task { await seguir(ana, seguir: true) }
        try await transporte.waitForPending(1)
        // Otimista: antes de o servidor responder, o aparelho já está "seguindo".
        #expect(try await repo.estaSeguindo(ana.id))
        #expect(await observacao.next() == true)

        let chamada = try #require(await transporte.pendingCalls.first)
        #expect(chamada.request.httpMethod == "POST")
        #expect(chamada.request.url?.path() == "/v1/seguindo/cam-1001")
        await transporte.respond(
            to: chamada.id, status: 503,
            body: Data(#"{"erro":{"codigo":"indisponivel","mensagem":"Tente mais tarde"}}"#.utf8)
        )

        #expect(await envio.value == .revertido(seguindo: false, erro: .servidorIndisponivel))
        #expect(await observacao.next() == false)
        #expect(try await repo.estaSeguindo(ana.id) == false)
        #expect(try await repo.pendentes().isEmpty)
    }

    @Test("SeguirPessoa com 503 das fixtures (modo falha) reverte")
    func seguirComFalhaDasFixtures() async throws {
        let ambiente = try AmbienteDeTeste(failAll: true)
        let repo = DefaultSeguindoRepository(client: ambiente.client, database: ambiente.database)
        let ana = try PessoaResumo(dto: PessoaResumoDTO(id: "cam-1001", nome: "Ana Ribeiro", cargo: "deputada_federal", partido: "PEX", uf: "PB", iniciais: "AR"))

        #expect(await SeguirPessoa(repository: repo)(ana, seguir: true) == .revertido(seguindo: false, erro: .servidorIndisponivel))
        #expect(try await repo.estaSeguindo(ana.id) == false)
    }

    @Test("SeguirPessoa com sucesso (204) e deixar de seguir")
    func seguirComSucesso() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultSeguindoRepository(client: ambiente.client, database: ambiente.database)
        let seguir = SeguirPessoa(repository: repo)
        let ana = try PessoaResumo(dto: PessoaResumoDTO(id: "cam-1001", nome: "Ana Ribeiro", cargo: "deputada_federal", partido: "PEX", uf: "PB", iniciais: "AR"))

        #expect(await seguir(ana, seguir: true) == .confirmado(seguindo: true))
        #expect(await repo.observarSeguidos().primeiros(1) == [[ana]])
        #expect(await seguir.alternar(ana) == .confirmado(seguindo: false))
        #expect(try await repo.estaSeguindo(ana.id) == false)
    }

    @Test("SeguirPessoa sem conexão: fica na fila_envio (no banco) e o reenvio confirma")
    func seguirSemConexaoEReenvio() async throws {
        let semRede = Mutex(true)
        let transporte = ClosureTransport { request, _ in
            if semRede.withLock({ $0 }) { throw URLError(.notConnectedToInternet) }
            return .stub(204, body: "", url: request.url!)
        }
        let database = try AppDatabase.inMemory()
        let client = HTTPClient(baseURL: APIEnvironment.padrao.baseURL, transport: transporte)
        let repo = DefaultSeguindoRepository(client: client, database: database)
        let seguir = SeguirPessoa(repository: repo, agora: { Date(timeIntervalSince1970: 100) })
        let ana = try PessoaResumo(dto: PessoaResumoDTO(id: "cam-1001", nome: "Ana Ribeiro", cargo: "deputada_federal", partido: "PEX", uf: "PB", iniciais: "AR"))

        #expect(await seguir(ana, seguir: true) == .pendente(seguindo: true))
        #expect(try await repo.estaSeguindo(ana.id))
        #expect(try await repo.pendentes() == [EnvioSeguir(pessoa: ana, seguir: true, tentativas: 1, criadoEm: Date(timeIntervalSince1970: 100))])
        #expect(try await database.fila(tipo: "seguir").map(\.alvoId) == ["cam-1001"])

        semRede.withLock { $0 = false }
        #expect(await seguir.reenviarPendentes().map(\.1) == [.confirmado(seguindo: true)])
        #expect(try await repo.pendentes().isEmpty)
        #expect(try await repo.estaSeguindo(ana.id))
    }

    @Test("Seguidos iniciais vêm de GET /v1/seguindo uma vez só; depois a lista é só do aparelho")
    func importarSeguidos() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultSeguindoRepository(client: ambiente.client, database: ambiente.database)

        #expect(try await repo.importarSeguidosIniciais())
        let seguidos = await repo.observarSeguidos().primeiros(1).first ?? []
        #expect(seguidos.map(\.id.rawValue) == ["cam-1001", "cam-1002", "sen-2001"])

        try await repo.marcar(seguidos[1], seguindo: false)
        #expect(try await repo.importarSeguidosIniciais() == false)
        #expect(await repo.observarSeguidos().primeiros(1).first?.map(\.id.rawValue) == ["cam-1001", "sen-2001"])
    }
}
