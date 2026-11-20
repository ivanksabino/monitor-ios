import APIClient
import Domain
import Foundation

/// Chamada de rede com o erro já no idioma do domínio: `NetworkError` vira `AppError`, e cancelamento
/// vira `CancellationError` (a tela saiu; quem chama não mostra nada).
func chamarAPI<Valor>(_ operacao: () async throws(NetworkError) -> Valor) async throws -> Valor {
    do {
        return try await operacao()
    } catch {
        guard let erro = AppError(error) else { throw CancellationError() }
        throw erro
    }
}

/// Falha do banco local, no idioma do domínio.
func noBanco<Valor>(_ operacao: () async throws -> Valor) async throws -> Valor {
    do {
        return try await operacao()
    } catch is CancellationError {
        throw CancellationError()
    } catch let erro as AppError {
        throw erro
    } catch {
        throw AppError.desconhecido
    }
}

extension AsyncThrowingStream where Failure == any Error {
    /// Observação do banco convertida para o fluxo do domínio. Valor que não converte (`nil`) é pulado e
    /// valor igual ao último emitido também (ex.: revalidação que só regravou `salvo_em`); erro do banco
    /// encerra o fluxo (a tela fica com o último valor).
    func mapeado<Valor: Sendable & Equatable>(_ transformar: @escaping @Sendable (Element) -> Valor?) -> AsyncStream<Valor> where Element: Sendable {
        AsyncStream { continuation in
            let tarefa = Task {
                var ultimo: Valor?
                do {
                    for try await elemento in self {
                        guard let valor = transformar(elemento), valor != ultimo else { continue }
                        ultimo = valor
                        continuation.yield(valor)
                    }
                } catch {}
                continuation.finish()
            }
            continuation.onTermination = { _ in tarefa.cancel() }
        }
    }
}
