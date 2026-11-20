import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Testing
import TestSupport

/// `SeguirPessoa` com o banco real e um transporte que segura cada chamada até o teste responder:
/// cancelamento de quem chama e chamadas concorrentes para a mesma pessoa.
@Suite("SeguirPessoa: cancelamento e concorrência (banco real)")
struct SeguirPessoaConcorrenciaTests {
    private let transporte = ControllableTransport()
    private let repo: DefaultSeguindoRepository
    private let seguir: SeguirPessoa
    private let ana: PessoaResumo

    init() throws {
        let client = HTTPClient(baseURL: APIEnvironment.padrao.baseURL, transport: transporte)
        repo = DefaultSeguindoRepository(client: client, database: try AppDatabase.inMemory())
        seguir = SeguirPessoa(repository: repo)
        ana = try PessoaResumo(dto: PessoaResumoDTO(id: "cam-1001", nome: "Ana Ribeiro", cargo: "deputada_federal", partido: "PEX", uf: "PB", iniciais: "AR"))
    }

    private func chamadaPendente() async throws -> ControllableTransport.Call {
        try await transporte.waitForPending(1)
        return try #require(await transporte.pendingCalls.first)
    }

    private func responder503(_ chamada: ControllableTransport.Call) async {
        await transporte.respond(
            to: chamada.id, status: 503,
            body: Data(#"{"erro":{"codigo":"indisponivel","mensagem":"Tente mais tarde"}}"#.utf8)
        )
    }

    @Test("Quem chama cancela durante o POST: o envio continua e o servidor confirma")
    func cancelamentoNaoInterrompeEnvio() async throws {
        let tarefa = Task { await seguir(ana, seguir: true) }
        let post = try await chamadaPendente()
        // Fila primeiro: se o app morrer agora, o próximo launch reenvia.
        #expect(try await repo.pendentes().map(\.seguir) == [true])

        tarefa.cancel()
        try await Task.sleep(for: .milliseconds(30))
        #expect(await transporte.cancelledCallIDs.isEmpty)

        await transporte.respond(to: post.id, status: 204, body: Data())
        #expect(await tarefa.value == .confirmado(seguindo: true))
        #expect(try await repo.estaSeguindo(ana.id))
        #expect(try await repo.pendentes().isEmpty)
    }

    @Test("Quem chama cancela e a rede cai: o estado novo fica e o envio continua na fila")
    func cancelamentoComRedeFora() async throws {
        let tarefa = Task { await seguir(ana, seguir: true) }
        let post = try await chamadaPendente()
        tarefa.cancel()

        await transporte.fail(post.id, with: .notConnectedToInternet)
        #expect(await tarefa.value == .enfileirado(seguindo: true))
        #expect(try await repo.estaSeguindo(ana.id))
        #expect(try await repo.pendentes().map(\.seguir) == [true])
    }

    @Test("Seguir (POST lento) e logo deixar de seguir: a segunda espera a primeira; no fim, fila vazia e não segue")
    func chamadasOpostasConcorrentes() async throws {
        let primeira = Task { await seguir(ana, seguir: true) }
        let post = try await chamadaPendente()
        let segunda = Task { await seguir(ana, seguir: false) }

        try await Task.sleep(for: .milliseconds(30))
        #expect(await transporte.calls.count == 1)   // o DELETE não sai antes de o POST terminar

        await transporte.fail(post.id, with: .notConnectedToInternet)
        #expect(await primeira.value == .enfileirado(seguindo: true))

        let delete = try await chamadaPendente()
        #expect(delete.request.httpMethod == "DELETE")
        await transporte.respond(to: delete.id, status: 204, body: Data())
        #expect(await segunda.value == .confirmado(seguindo: false))
        #expect(try await repo.estaSeguindo(ana.id) == false)
        #expect(try await repo.pendentes().isEmpty)
    }

    @Test("Reenvio da fila e toque do usuário na mesma pessoa não se atropelam; a reversão é anunciada")
    func reenvioConcorrenteComUsuario() async throws {
        let offline = Task { await seguir(ana, seguir: true) }
        await transporte.fail(try await chamadaPendente().id, with: .notConnectedToInternet)
        #expect(await offline.value == .enfileirado(seguindo: true))

        let reenvio = Task { await seguir.reenviarPendentes() }
        let post = try await chamadaPendente()
        let usuario = Task { await seguir(ana, seguir: false) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await transporte.calls.count == 2)

        await responder503(post)
        #expect(await reenvio.value.map(\.1) == [.revertido(seguindo: false, erro: .servidorIndisponivel)])
        #expect(await usuario.value == .confirmado(seguindo: false))
        #expect(await transporte.calls.count == 2)   // já estava no estado pedido: sem rede
        #expect(try await repo.estaSeguindo(ana.id) == false)
        #expect(try await repo.pendentes().isEmpty)

        var reversoes = seguir.reversoes.makeAsyncIterator()
        #expect(await reversoes.next() == ReversaoSeguir(pessoa: ana, seguindo: false, erro: .servidorIndisponivel))
    }
}
