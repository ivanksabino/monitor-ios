import Foundation

/// Resultado de seguir/deixar de seguir.
public enum ResultadoSeguir: Sendable, Hashable {
    /// O servidor confirmou; o aparelho já mostrava o estado novo.
    case confirmado(seguindo: Bool)
    /// Sem conexão: o estado novo fica no aparelho e o envio vai para a fila de reenvio.
    case enfileirado(seguindo: Bool)
    /// O servidor recusou: o estado voltou ao anterior. A tela anuncia o erro (a11y §10).
    case revertido(seguindo: Bool, erro: AppError)

    /// Estado final no aparelho.
    public var seguindo: Bool {
        switch self {
        case .confirmado(let seguindo), .enfileirado(let seguindo), .revertido(let seguindo, _): seguindo
        }
    }
}

/// Reversão que aconteceu sem ninguém esperando pela resposta (reenvio da fila no launch ou na volta da
/// conexão). A camada de UI anuncia (a11y §10).
public struct ReversaoSeguir: Sendable, Hashable {
    public let pessoa: PessoaResumo
    /// Estado que voltou a valer no aparelho.
    public let seguindo: Bool
    public let erro: AppError

    public init(pessoa: PessoaResumo, seguindo: Bool, erro: AppError) {
        self.pessoa = pessoa
        self.seguindo = seguindo
        self.erro = erro
    }
}

/// Seguir ou deixar de seguir um parlamentar.
///
/// Regras:
/// 1. **Otimista**: grava o estado novo no aparelho antes da rede (quem observa vê na hora).
/// 2. **Fila primeiro** (*outbox*): o envio entra em `fila_envio` antes de ir à rede e só sai com a resposta.
///    Se o app morrer no meio, o reenvio do próximo launch termina o trabalho. Uma entrada por pessoa;
///    vale a intenção mais recente.
/// 3. **Sem conexão** (`semConexao`): mantém o estado novo e o envio fica na fila. `reenviarPendentes()`
///    tenta de novo; depois de `maxTentativas` falhas de conexão, desiste e reverte.
/// 4. **Reversão**: qualquer outra falha (ex.: `503`, `429`, `404`) devolve o estado anterior. Se havia
///    um envio pendente de intenção oposta (seguiu offline e agora deixou de seguir), ele volta para a fila:
///    o servidor ainda não sabe dele.
///
/// Concorrência:
/// - **Uma operação por pessoa por vez.** Actors são reentrantes em cada `await`, então o actor sozinho não
///   basta: as operações de uma mesma pessoa (inclusive o reenvio da fila) entram numa cadeia e cada uma
///   espera a anterior terminar. Pessoas diferentes seguem em paralelo.
/// - **Cancelamento de quem chama não interrompe o envio.** O trabalho roda numa `Task` própria; a tela
///   que saiu não deixa o aparelho, a fila e o servidor divergirem.
public actor SeguirPessoa {
    private let repository: any SeguindoRepository
    private let maxTentativas: Int
    private let agora: @Sendable () -> Date
    private var emAndamento: [Pessoa.ID: Task<ResultadoSeguir?, Never>] = [:]
    private let continuacaoReversoes: AsyncStream<ReversaoSeguir>.Continuation

    /// Reversões do reenvio da fila (quem tocou em "Seguir" já recebe o próprio resultado).
    /// Um único consumidor (a camada de UI que anuncia).
    public nonisolated let reversoes: AsyncStream<ReversaoSeguir>

    private enum Operacao: Sendable {
        case definir(PessoaResumo, seguir: Bool)
        case alternar(PessoaResumo)
        case reenviar(Pessoa.ID)
    }

    public init(
        repository: any SeguindoRepository,
        maxTentativas: Int = 5,
        agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.repository = repository
        self.maxTentativas = maxTentativas
        self.agora = agora
        (reversoes, continuacaoReversoes) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(20))
    }

    deinit {
        continuacaoReversoes.finish()
    }

    /// Leva `pessoa` ao estado `seguir`.
    public func callAsFunction(_ pessoa: PessoaResumo, seguir: Bool) async -> ResultadoSeguir {
        await emSerie(pessoa.id, .definir(pessoa, seguir: seguir)) ?? .confirmado(seguindo: seguir)
    }

    /// Inverte o estado atual (lido na vez desta operação, depois das anteriores da mesma pessoa).
    public func alternar(_ pessoa: PessoaResumo) async -> ResultadoSeguir {
        await emSerie(pessoa.id, .alternar(pessoa)) ?? .confirmado(seguindo: false)
    }

    /// Reenvia a fila (no launch e quando a conexão volta). Devolve o resultado de cada envio, em ordem.
    /// Reversões também saem em `reversoes`. Se quem chama cancelar, o envio em curso termina e o resto
    /// fica na fila para a próxima vez.
    @discardableResult
    public func reenviarPendentes() async -> [(PessoaResumo.ID, ResultadoSeguir)] {
        guard let pendentes = try? await repository.pendentes() else { return [] }
        var resultados: [(PessoaResumo.ID, ResultadoSeguir)] = []
        for envio in pendentes {
            if Task.isCancelled { break }
            // A entrada pode ter mudado ou sumido enquanto esperava a vez: `reenviar` relê a fila.
            if let resultado = await emSerie(envio.pessoa.id, .reenviar(envio.pessoa.id)) {
                resultados.append((envio.pessoa.id, resultado))
            }
        }
        return resultados
    }

    // MARK: - Serialização

    /// Põe a operação no fim da cadeia da pessoa, numa `Task` que não herda o cancelamento de quem chama.
    private func emSerie(_ id: Pessoa.ID, _ operacao: Operacao) async -> ResultadoSeguir? {
        let anterior = emAndamento[id]
        let tarefa = Task {
            _ = await anterior?.value
            return await self.executar(operacao)
        }
        emAndamento[id] = tarefa
        let resultado = await tarefa.value
        if emAndamento[id] == tarefa { emAndamento[id] = nil }
        return resultado
    }

    private func executar(_ operacao: Operacao) async -> ResultadoSeguir? {
        switch operacao {
        case .definir(let pessoa, let seguir):
            return await definir(pessoa, seguir: seguir)
        case .alternar(let pessoa):
            let atual = (try? await repository.estaSeguindo(pessoa.id)) ?? false
            return await definir(pessoa, seguir: !atual)
        case .reenviar(let id):
            guard let envio = try? await pendente(id) else { return nil }
            let resultado = await enviar(envio, pendenteAnterior: nil)
            if case .revertido(let seguindo, let erro) = resultado {
                continuacaoReversoes.yield(ReversaoSeguir(pessoa: envio.pessoa, seguindo: seguindo, erro: erro))
            }
            return resultado
        }
    }

    // MARK: - Regra

    private func definir(_ pessoa: PessoaResumo, seguir: Bool) async -> ResultadoSeguir {
        let anterior: Bool
        let pendente: EnvioPendente?
        do {
            anterior = try await repository.estaSeguindo(pessoa.id)
            pendente = try await self.pendente(pessoa.id)
            // Já está no estado pedido e nada pendente: nada a enviar.
            if anterior == seguir, pendente == nil { return .confirmado(seguindo: seguir) }
            try await repository.marcar(pessoa, seguindo: seguir)
        } catch {
            return .revertido(seguindo: !seguir, erro: AppError.from(error) ?? .desconhecido)
        }
        let envio: EnvioPendente
        if let pendente, pendente.seguir == seguir {
            // Mesma intenção já na fila: reenvia com o histórico dela.
            envio = EnvioPendente(pessoa: pessoa, seguir: seguir, tentativas: pendente.tentativas, criadoEm: pendente.criadoEm)
        } else {
            envio = EnvioPendente(pessoa: pessoa, seguir: seguir, tentativas: 0, criadoEm: agora())
        }
        let oposto = pendente.flatMap { $0.seguir != seguir ? $0 : nil }
        return await enviar(envio, pendenteAnterior: oposto)
    }

    /// Fila primeiro, depois a rede.
    /// - Parameter pendenteAnterior: envio de intenção oposta que este substitui na fila; volta para a fila se o
    ///   servidor recusar este.
    private func enviar(_ envio: EnvioPendente, pendenteAnterior: EnvioPendente?) async -> ResultadoSeguir {
        try? await repository.enfileirar(envio)
        do {
            try await repository.enviar(envio.pessoa.id, seguindo: envio.seguir)
            try? await repository.removerDaFila(envio.pessoa.id)
            return .confirmado(seguindo: envio.seguir)
        } catch {
            let erro = AppError.from(error)
            let falhaDeConexao = erro == nil || erro == .semConexao
            let tentativas = envio.tentativas + 1
            if falhaDeConexao, tentativas < maxTentativas {
                let proximo = EnvioPendente(pessoa: envio.pessoa, seguir: envio.seguir, tentativas: tentativas, criadoEm: envio.criadoEm)
                if (try? await repository.enfileirar(proximo)) != nil {
                    return .enfileirado(seguindo: envio.seguir)
                }
            }
            return await reverter(envio, erro: erro ?? .semConexao, pendenteAnterior: pendenteAnterior)
        }
    }

    private func reverter(_ envio: EnvioPendente, erro: AppError, pendenteAnterior: EnvioPendente?) async -> ResultadoSeguir {
        try? await repository.marcar(envio.pessoa, seguindo: !envio.seguir)
        if let pendenteAnterior {
            try? await repository.enfileirar(pendenteAnterior)
        } else {
            try? await repository.removerDaFila(envio.pessoa.id)
        }
        return .revertido(seguindo: !envio.seguir, erro: erro)
    }

    private func pendente(_ id: Pessoa.ID) async throws -> EnvioPendente? {
        try await repository.pendentes().first { $0.pessoa.id == id }
    }
}
