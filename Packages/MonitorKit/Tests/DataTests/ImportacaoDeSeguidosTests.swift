@testable import Data
import Domain
import Foundation
import Testing
import TestSupport

/// Contador de chamadas compartilhado com a closure de importação.
private actor Tentativas {
    private(set) var feitas = 0
    private var falhas: [AppError]

    init(falhas: [AppError] = []) {
        self.falhas = falhas
    }

    func tentar() throws {
        feitas += 1
        if !falhas.isEmpty { throw falhas.removeFirst() }
    }
}

@Suite("Importação inicial dos seguidos (status observável)")
struct ImportacaoDeSeguidosTests {
    @Test("Sucesso: concluída, e não vai de novo à rede")
    func sucesso() async {
        let tentativas = Tentativas()
        let importacao = DefaultImportacaoDeSeguidos { try await tentativas.tentar() }
        #expect(await importacao.importar() == .concluida)
        #expect(await importacao.importar() == .concluida)
        #expect(await tentativas.feitas == 1)
    }

    @Test("Falha vira status; importar de novo tenta outra vez")
    func falhaERetry() async {
        let tentativas = Tentativas(falhas: [.semConexao])
        let importacao = DefaultImportacaoDeSeguidos { try await tentativas.tentar() }
        #expect(await importacao.importar() == .falhou(.semConexao))
        #expect(await importacao.importar() == .concluida)
        #expect(await tentativas.feitas == 2)
    }

    @Test("Quem observa recebe o status atual e cada mudança")
    func observar() async throws {
        let portao = Portao()
        let importacao = DefaultImportacaoDeSeguidos { await portao.esperar() }
        var iterador = importacao.observarStatus().makeAsyncIterator()
        #expect(await iterador.next() == .importando)

        let tarefa = Task { await importacao.importar() }
        try await portao.aguardarChegadas(1)
        await portao.abrir()
        #expect(await tarefa.value == .concluida)
        // `importando` de novo (início da importação) e depois `concluida`; o buffer guarda só o mais novo.
        var ultimo: StatusImportacao?
        while ultimo != .concluida { ultimo = await iterador.next() }
        #expect(ultimo == .concluida)
    }

    @Test("Duas chamadas ao mesmo tempo fazem uma importação só")
    func umaPorVez() async throws {
        let portao = Portao()
        let tentativas = Tentativas()
        let importacao = DefaultImportacaoDeSeguidos {
            try await tentativas.tentar()
            await portao.esperar()
        }
        async let primeira = importacao.importar()
        try await portao.aguardarChegadas(1)
        async let segunda = importacao.importar()
        try await Task.sleep(for: .milliseconds(20))
        await portao.abrir()
        #expect(await [primeira, segunda] == [.concluida, .concluida])
        #expect(await tentativas.feitas == 1)
    }
}
