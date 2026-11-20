import Domain
import Foundation

/// `ImportacaoDeSeguidos` sobre o `DefaultSeguindoRepository`: guarda o status e avisa quem observa.
///
/// Uma importação por vez: chamadas durante uma importação esperam a mesma. Depois de `concluida`, não vai
/// mais à rede. Cancelada (o app saiu antes da resposta), volta a `importando` sem erro.
public actor DefaultImportacaoDeSeguidos: ImportacaoDeSeguidos {
    private let importarAgora: @Sendable () async throws -> Void
    private var status: StatusImportacao = .importando
    private var emCurso: Task<StatusImportacao, Never>?
    private var observadores: [UUID: AsyncStream<StatusImportacao>.Continuation] = [:]

    public init(repository: DefaultSeguindoRepository) {
        self.init { _ = try await repository.importarSeguidosIniciais() }
    }

    /// - Parameter importar: a importação em si (lança `AppError` ou `CancellationError`).
    public init(importar: @escaping @Sendable () async throws -> Void) {
        importarAgora = importar
    }

    public nonisolated func observarStatus() -> AsyncStream<StatusImportacao> {
        let (stream, continuation) = AsyncStream.makeStream(of: StatusImportacao.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { _ in Task { await self.remover(id) } }
        Task { await self.registrar(id, continuation) }
        return stream
    }

    @discardableResult
    public func importar() async -> StatusImportacao {
        if status == .concluida { return status }
        if let emCurso { return await emCurso.value }
        definir(.importando)
        let importarAgora = importarAgora
        let tarefa = Task { () -> StatusImportacao in
            do {
                try await importarAgora()
                return .concluida
            } catch {
                return AppError.from(error).map(StatusImportacao.falhou) ?? .importando
            }
        }
        emCurso = tarefa
        let resultado = await tarefa.value
        emCurso = nil
        definir(resultado)
        return resultado
    }

    private func definir(_ novo: StatusImportacao) {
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
