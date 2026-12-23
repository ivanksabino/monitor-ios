import Domain
import Foundation

// Dublês dos repositórios do Domain para testes de ViewModel e de factory.
// Todos em memória; os que falam com "a rede" podem segurar a resposta num `Portao` para o teste
// conferir o estado intermediário (ex.: Seguir otimista antes do servidor responder).

/// Ponto de espera controlado pelo teste: quem chama `esperar()` fica suspenso até `abrir()`.
public actor Portao {
    private var aberto = false
    private var esperando: [CheckedContinuation<Void, Never>] = []
    public private(set) var chegadas = 0

    public init(aberto: Bool = false) {
        self.aberto = aberto
    }

    public func esperar() async {
        chegadas += 1
        guard !aberto else { return }
        await withCheckedContinuation { esperando.append($0) }
    }

    /// Libera quem está esperando e todos os próximos.
    public func abrir() {
        aberto = true
        let fila = esperando
        esperando = []
        fila.forEach { $0.resume() }
    }

    /// Espera até `quantas` chamadas terem chegado ao portão.
    public func aguardarChegadas(_ quantas: Int, timeout: Duration = .seconds(5)) async throws {
        let limite = ContinuousClock.now + timeout
        while chegadas < quantas {
            guard ContinuousClock.now < limite else { throw TempoEsgotado() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

public struct TempoEsgotado: Error {
    public init() {}
}

/// Espera uma condição do MainActor ficar verdadeira (estado de ViewModel que muda em outra Task).
@MainActor
public func aguardar(timeout: Duration = .seconds(5), _ condicao: @MainActor () -> Bool) async throws {
    let limite = ContinuousClock.now + timeout
    while !condicao() {
        guard ContinuousClock.now < limite else { throw TempoEsgotado() }
        try await Task.sleep(for: .milliseconds(5))
    }
}

// MARK: - Dados de exemplo (fictícios)

public enum ExemplosDeDominio {
    public static let ana = PessoaResumo(
        id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR"
    )

    /// 8 de março de 2027, 10h em Brasília.
    public static let dataBase = Date(timeIntervalSince1970: 1_804_510_800)

    public static func pessoa(_ id: Pessoa.ID = "cam-1001", nome: String = "Ana Ribeiro") -> Pessoa {
        Pessoa(
            id: id, nome: nome, cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR", emExercicio: true,
            mandato: Mandato(inicio: 2027, fim: 2031, numero: 1),
            resumo: ResumoMandato(
                ano: 2027, presencaPct: 92, projetosApresentados: 14,
                cota: Dinheiro(centavos: 11_234_018), emendasEmpenhadas: Dinheiro(centavos: 840_000_000)
            ),
            numeros: NumerosMandato(
                presencaUltimas: (1...20).map { $0 != 6 && $0 != 15 },
                cota: Dinheiro(centavos: 11_234_018),
                emendasPagas: Dinheiro(centavos: 310_000_000),
                emendasEmpenhadas: Dinheiro(centavos: 840_000_000),
                patrimonioTSE: Patrimonio(ano: 2026, valor: Dinheiro(centavos: 124_000_000)),
                votouComPartidoPct: 94,
                fontes: ["Câmara dos Deputados", "TSE", "Portal da Transparência"]
            ),
            atualizadoEm: dataBase
        )
    }

    /// Como a API real responde hoje: sem `resumo`, `numeros` e `mandato.numero` (D-39).
    public static func pessoaSemNumeros(resumo: ResumoMandato? = nil, numeros: NumerosMandato? = nil) -> Pessoa {
        Pessoa(
            id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR",
            emExercicio: true, mandato: Mandato(inicio: 2027, fim: 2031, numero: nil),
            resumo: resumo, numeros: numeros, atualizadoEm: dataBase
        )
    }

    public static func post(_ numero: Int, pessoa: Pessoa.ID = "cam-1001", temExplicacao: Bool = false) -> Post {
        Post(
            id: Post.ID("post-\(numero)"), tipo: .apresentou, pessoaID: pessoa,
            publicadoEm: dataBase.addingTimeInterval(TimeInterval(numero) * 86_400),
            titulo: "Post fictício \(numero)", corpo: "Corpo do post \(numero).",
            blocos: [], temExplicacao: temExplicacao
        )
    }

    /// `paginas` páginas de `porPagina` posts, com cursores `p2`, `p3`…; a última termina a lista.
    public static func paginas(_ paginas: Int, porPagina: Int = 4, pessoa: Pessoa.ID = "cam-1001") -> [String?: PaginaPosts] {
        var resultado: [String?: PaginaPosts] = [:]
        for indice in 0..<paginas {
            let cursor: String? = indice == 0 ? nil : "p\(indice + 1)"
            let proximo: String? = indice == paginas - 1 ? nil : "p\(indice + 2)"
            let itens = (0..<porPagina).map { post(indice * porPagina + $0 + 1, pessoa: pessoa) }
            resultado[cursor] = Pagina(itens: itens, proximoCursor: proximo)
        }
        return resultado
    }
}

// MARK: - Repositórios

/// `PessoaRepository` em memória: `salva` é o cache, `rede` responde a revalidação.
/// `segurarProxima(em:)` faz a próxima revalidação esperar um `Portao`; a resposta é a de `rede` no momento
/// em que o portão abre (o teste pode trocar a resposta enquanto a chamada está presa).
public actor FakePessoaRepository: PessoaRepository {
    public var salva: Pessoa?
    public var rede: Result<Pessoa, AppError>
    public private(set) var politicas: [PoliticaRede] = []
    private var portoes: [Portao] = []

    public init(salva: Pessoa? = nil, rede: Result<Pessoa, AppError>) {
        self.salva = salva
        self.rede = rede
    }

    public func responder(_ rede: Result<Pessoa, AppError>) {
        self.rede = rede
    }

    /// A próxima revalidação (em ordem de chegada) espera `portao` abrir.
    public func segurarProxima(em portao: Portao) {
        portoes.append(portao)
    }

    public func pessoaSalva(_ id: Pessoa.ID) async -> Pessoa? { salva }

    public func revalidarPessoa(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> Pessoa {
        politicas.append(politica)
        if !portoes.isEmpty {
            let portao = portoes.removeFirst()
            await portao.esperar()
        }
        let pessoa = try rede.get()
        salva = pessoa
        return pessoa
    }

    public nonisolated func observarPessoa(_ id: Pessoa.ID) -> AsyncStream<Pessoa?> { AsyncStream { $0.finish() } }
}

/// `PostsRepository` em memória: uma página por cursor (`nil` = primeira). `falhas` faz a próxima busca
/// daquele cursor falhar uma vez.
public actor FakePostsRepository: PostsRepository {
    public var paginas: [String?: PaginaPosts]
    public var salvos: PaginaPosts?
    private var falhas: [String?: AppError] = [:]
    public private(set) var pedidos: [String?] = []

    public init(paginas: [String?: PaginaPosts], salvos: PaginaPosts? = nil) {
        self.paginas = paginas
        self.salvos = salvos
    }

    /// A próxima busca de `cursor` falha com `erro` (uma vez).
    public func falharUmaVez(cursor: String?, com erro: AppError) {
        falhas[cursor] = erro
    }

    public func postsSalvos(de pessoa: Pessoa.ID) async -> PaginaPosts? { salvos }

    public func buscarPosts(de pessoa: Pessoa.ID, cursor: String?, politica: PoliticaRede) async throws -> PaginaPosts {
        pedidos.append(cursor)
        if let erro = falhas.removeValue(forKey: cursor) { throw erro }
        guard let pagina = paginas[cursor] else { throw AppError.naoEncontrado }
        return pagina
    }

    public func postSalvo(_ id: Post.ID) async -> Post? {
        paginas.values.flatMap(\.itens).first { $0.id == id }
    }

    public nonisolated func observarPosts(de pessoa: Pessoa.ID) -> AsyncStream<[Post]> { AsyncStream { $0.finish() } }
}

/// `SeguindoRepository` em memória. `respostas` decide o que o servidor responde a cada envio (em ordem;
/// lista vazia = sucesso). Com `portao`, cada envio espera o teste abrir antes de responder.
public actor FakeSeguindoRepository: SeguindoRepository {
    public private(set) var seguidos: [PessoaResumo]
    private var fila: [Pessoa.ID: EnvioSeguir] = [:]
    private var respostas: [AppError?]
    private let portao: Portao?
    public private(set) var envios: [(id: Pessoa.ID, seguindo: Bool)] = []
    private var observadores: [UUID: AsyncStream<[PessoaResumo]>.Continuation] = [:]

    public init(seguindo: [PessoaResumo] = [], respostas: [AppError?] = [], portao: Portao? = nil) {
        seguidos = seguindo
        self.respostas = respostas
        self.portao = portao
    }

    public func responder(_ respostas: [AppError?]) { self.respostas = respostas }

    /// Troca a lista de seguidos (como a importação inicial) e avisa quem observa.
    public func definirSeguidos(_ pessoas: [PessoaResumo]) {
        seguidos = pessoas
        observadores.values.forEach { $0.yield(pessoas) }
    }

    public func estaSeguindo(_ id: Pessoa.ID) async throws -> Bool { seguidos.contains { $0.id == id } }

    public func marcar(_ pessoa: PessoaResumo, seguindo: Bool) async throws {
        seguidos.removeAll { $0.id == pessoa.id }
        if seguindo { seguidos.append(pessoa) }
        observadores.values.forEach { $0.yield(seguidos) }
    }

    public func enviar(_ id: Pessoa.ID, seguindo: Bool) async throws {
        envios.append((id, seguindo))
        await portao?.esperar()
        let resposta = respostas.isEmpty ? nil : respostas.removeFirst()
        if let resposta { throw resposta }
    }

    public func enfileirar(_ envio: EnvioSeguir) async throws { fila[envio.pessoa.id] = envio }
    public func removerDaFila(_ id: Pessoa.ID) async throws { fila[id] = nil }
    public func pendentes() async throws -> [EnvioSeguir] { fila.values.sorted { $0.criadoEm < $1.criadoEm } }

    public nonisolated func observarSeguidos() -> AsyncStream<[PessoaResumo]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [PessoaResumo].self)
        let id = UUID()
        Task { await self.registrar(id, continuation) }
        continuation.onTermination = { _ in Task { await self.remover(id) } }
        return stream
    }

    /// Deriva de `observarSeguidos()`: emite o valor atual e cada mudança de "estou seguindo `id`?".
    public nonisolated func observarSeguindo(_ id: Pessoa.ID) -> AsyncStream<Bool> {
        let seguidos = observarSeguidos()
        return AsyncStream { continuation in
            let tarefa = Task {
                var ultimo: Bool?
                for await lista in seguidos {
                    let seguindo = lista.contains { $0.id == id }
                    if seguindo != ultimo {
                        ultimo = seguindo
                        continuation.yield(seguindo)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in tarefa.cancel() }
        }
    }

    private func registrar(_ id: UUID, _ continuation: AsyncStream<[PessoaResumo]>.Continuation) {
        observadores[id] = continuation
        continuation.yield(seguidos)
    }

    private func remover(_ id: UUID) {
        observadores[id] = nil
    }
}

/// `ImportacaoDeSeguidos` em memória. `respostas` decide o resultado de cada `importar()` (em ordem;
/// `nil` ou lista vazia = sucesso). Com `portao`, cada importação espera o teste abrir.
public actor FakeImportacaoDeSeguidos: ImportacaoDeSeguidos {
    public private(set) var status: StatusImportacao
    public private(set) var chamadas = 0
    private var respostas: [AppError?]
    private let portao: Portao?
    private var observadores: [UUID: AsyncStream<StatusImportacao>.Continuation] = [:]

    public init(status: StatusImportacao = .concluida, respostas: [AppError?] = [], portao: Portao? = nil) {
        self.status = status
        self.respostas = respostas
        self.portao = portao
    }

    public nonisolated func observarStatus() -> AsyncStream<StatusImportacao> {
        let (stream, continuation) = AsyncStream.makeStream(of: StatusImportacao.self)
        let id = UUID()
        Task { await self.registrar(id, continuation) }
        continuation.onTermination = { _ in Task { await self.remover(id) } }
        return stream
    }

    @discardableResult
    public func importar() async -> StatusImportacao {
        chamadas += 1
        definir(.importando)
        await portao?.esperar()
        let resposta = respostas.isEmpty ? nil : respostas.removeFirst()
        definir(resposta.map(StatusImportacao.falhou) ?? .concluida)
        return status
    }

    /// Troca o status e avisa quem observa (ex.: a importação do launch terminou).
    public func definir(_ novo: StatusImportacao) {
        status = novo
        observadores.values.forEach { $0.yield(novo) }
    }

    private func registrar(_ id: UUID, _ continuation: AsyncStream<StatusImportacao>.Continuation) {
        observadores[id] = continuation
        continuation.yield(status)
    }

    private func remover(_ id: UUID) {
        observadores[id] = nil
    }
}
