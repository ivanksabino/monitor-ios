import Domain
import Foundation
import Testing

@Suite("SeguirPessoa: otimista, fila de reenvio e reversão")
struct SeguirPessoaTests {
    @Test("Sucesso: grava no aparelho antes da rede e confirma")
    func sucesso() async {
        let repo = FakeSeguindoRepository()
        let seguir = SeguirPessoa(repository: repo)

        #expect(await seguir(anaRibeiro, seguir: true) == .confirmado(seguindo: true))
        let envio = await repo.envios.first
        #expect(envio?.seguindo == true)
        #expect(envio?.localNaHora == true)   // otimista: o aparelho já mostrava "Seguindo"
        #expect(await repo.seguidos[anaRibeiro.id] != nil)
        #expect(await repo.fila.isEmpty)
    }

    @Test("Servidor recusa (503): volta ao estado anterior e não fica na fila")
    func falha503Reverte() async {
        let repo = FakeSeguindoRepository(respostas: [.servidorIndisponivel])
        let seguir = SeguirPessoa(repository: repo)

        #expect(await seguir(anaRibeiro, seguir: true) == .revertido(seguindo: false, erro: .servidorIndisponivel))
        #expect(await repo.envios.first?.localNaHora == true)
        #expect(await repo.seguidos[anaRibeiro.id] == nil)
        #expect(await repo.fila.isEmpty)
    }

    @Test("Deixar de seguir com falha volta a seguir")
    func deixarDeSeguirReverte() async {
        let repo = FakeSeguindoRepository(seguindo: [anaRibeiro], respostas: [.naoEncontrado])
        let resultado = await SeguirPessoa(repository: repo)(anaRibeiro, seguir: false)
        #expect(resultado == .revertido(seguindo: true, erro: .naoEncontrado))
        #expect(await repo.seguidos[anaRibeiro.id] == anaRibeiro)
    }

    @Test("Sem conexão: mantém o estado novo e enfileira; reenvio confirma e esvazia a fila")
    func semConexaoEnfileiraEReenvia() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao])
        let seguir = SeguirPessoa(repository: repo, agora: { Date(timeIntervalSince1970: 10) })

        #expect(await seguir(anaRibeiro, seguir: true) == .enfileirado(seguindo: true))
        #expect(await repo.seguidos[anaRibeiro.id] != nil)
        #expect(await repo.fila[anaRibeiro.id] == EnvioPendente(pessoa: anaRibeiro, seguir: true, tentativas: 1, criadoEm: Date(timeIntervalSince1970: 10)))

        let resultados = await seguir.reenviarPendentes()
        #expect(resultados.map(\.1) == [.confirmado(seguindo: true)])
        #expect(await repo.fila.isEmpty)
        #expect(await repo.seguidos[anaRibeiro.id] != nil)
    }

    @Test("Reenvio que o servidor recusa reverte e tira da fila")
    func reenvioRecusado() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao, .servidorIndisponivel])
        let seguir = SeguirPessoa(repository: repo)
        _ = await seguir(anaRibeiro, seguir: true)

        let resultados = await seguir.reenviarPendentes()
        #expect(resultados.map(\.1) == [.revertido(seguindo: false, erro: .servidorIndisponivel)])
        #expect(await repo.seguidos[anaRibeiro.id] == nil)
        #expect(await repo.fila.isEmpty)
    }

    @Test("Depois de maxTentativas sem conexão, desiste e reverte")
    func desisteDepoisDoLimite() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao, .semConexao, .semConexao])
        let seguir = SeguirPessoa(repository: repo, maxTentativas: 3)

        #expect(await seguir(anaRibeiro, seguir: true) == .enfileirado(seguindo: true))
        #expect(await seguir.reenviarPendentes().map(\.1) == [.enfileirado(seguindo: true)])
        #expect(await repo.fila[anaRibeiro.id]?.tentativas == 2)
        #expect(await seguir.reenviarPendentes().map(\.1) == [.revertido(seguindo: false, erro: .semConexao)])
        #expect(await repo.fila.isEmpty)
        #expect(await repo.seguidos[anaRibeiro.id] == nil)
    }

    @Test("Intenção mais recente vale: seguir offline e depois deixar de seguir substitui a entrada da fila")
    func intencaoMaisRecente() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao, .semConexao])
        let seguir = SeguirPessoa(repository: repo)
        _ = await seguir(anaRibeiro, seguir: true)
        #expect(await seguir.alternar(anaRibeiro) == .enfileirado(seguindo: false))
        #expect(await repo.fila.count == 1)
        #expect(await repo.fila[anaRibeiro.id]?.seguir == false)
    }

    @Test("Seguiu offline e depois deixa de seguir com 503: volta a 'seguindo' e o POST pendente continua na fila")
    func opostoPendenteRecusado() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao, .servidorIndisponivel])
        let seguir = SeguirPessoa(repository: repo, agora: { Date(timeIntervalSince1970: 10) })
        #expect(await seguir(anaRibeiro, seguir: true) == .enfileirado(seguindo: true))

        #expect(await seguir(anaRibeiro, seguir: false) == .revertido(seguindo: true, erro: .servidorIndisponivel))
        #expect(await repo.seguidos[anaRibeiro.id] != nil)
        #expect(await repo.fila[anaRibeiro.id] == EnvioPendente(pessoa: anaRibeiro, seguir: true, tentativas: 1, criadoEm: Date(timeIntervalSince1970: 10)))
    }

    @Test("Fila primeiro: durante o envio a intenção já está na fila; com sucesso sai")
    func filaAntesDaRede() async {
        let repo = FakeSeguindoRepository()
        #expect(await SeguirPessoa(repository: repo)(anaRibeiro, seguir: true) == .confirmado(seguindo: true))
        #expect(await repo.envios.first?.naFilaNaHora == true)
        #expect(await repo.fila.isEmpty)
    }

    @Test("Reversão do reenvio sai no fluxo de reversões")
    func reversaoDoReenvioAnunciada() async {
        let repo = FakeSeguindoRepository(respostas: [.semConexao, .servidorIndisponivel])
        let seguir = SeguirPessoa(repository: repo)
        _ = await seguir(anaRibeiro, seguir: true)
        _ = await seguir.reenviarPendentes()

        var reversoes = seguir.reversoes.makeAsyncIterator()
        #expect(await reversoes.next() == ReversaoSeguir(pessoa: anaRibeiro, seguindo: false, erro: .servidorIndisponivel))
    }

    @Test("Já no estado pedido e nada pendente: não chama a rede")
    func semMudanca() async {
        let repo = FakeSeguindoRepository(seguindo: [anaRibeiro])
        #expect(await SeguirPessoa(repository: repo)(anaRibeiro, seguir: true) == .confirmado(seguindo: true))
        #expect(await repo.envios.isEmpty)
    }
}

@Suite("ObterPerfil: cache primeiro, revalida na rede")
struct ObterPerfilTests {
    @Test("Com cache: mostra o salvo revalidando e depois o da rede")
    func cacheDepoisRede() async {
        let repo = FakePessoaRepository(salva: pessoaDeTeste(nome: "Salva"), rede: .success(pessoaDeTeste(nome: "Nova")))
        let eventos = await ObterPerfil(repository: repo)("cam-1001").todos()

        #expect(eventos.map(\.pessoa?.nome) == ["Salva", "Nova"])
        #expect(eventos.map(\.origem) == [.cache, .rede])
        #expect(eventos.map(\.revalidando) == [true, false])
        #expect(await repo.politicas == [.padrao])
    }

    @Test("Com cache e rede fora: 'Mostrando dados salvos'")
    func cacheComErro() async {
        let repo = FakePessoaRepository(salva: pessoaDeTeste(), rede: .failure(.semConexao))
        let final = await ObterPerfil(repository: repo)("cam-1001").todos().last

        #expect(final?.pessoa != nil)
        #expect(final?.erro == .semConexao)
        #expect(final?.mostrandoDadosSalvos == true)
    }

    @Test("Sem cache e rede fora: erro sem pessoa")
    func semCacheComErro() async {
        let repo = FakePessoaRepository(salva: nil, rede: .failure(.servidorIndisponivel))
        let eventos = await ObterPerfil(repository: repo)("cam-1001").todos()

        #expect(eventos.map(\.pessoa) == [nil, nil])
        #expect(eventos.last?.erro == .servidorIndisponivel)
        #expect(eventos.last?.mostrandoDadosSalvos == false)
    }

    @Test("Pull-to-refresh ignora o cache HTTP; se falhar, o salvo continua valendo")
    func forcarRede() async {
        let repo = FakePessoaRepository(salva: pessoaDeTeste(nome: "Salva"), rede: .failure(.semConexao))
        let eventos = await ObterPerfil(repository: repo)("cam-1001", forcarRede: true).todos()

        #expect(eventos.map(\.pessoa?.nome) == ["Salva", "Salva"])
        #expect(eventos.last?.mostrandoDadosSalvos == true)
        #expect(await repo.politicas == [.ignorarCache])
    }
}
