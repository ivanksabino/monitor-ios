import Foundation

/// Um momento do carregamento de um perfil.
public struct PerfilCarregado: Sendable, Hashable {
    public enum Origem: Sendable, Hashable {
        /// Dado salvo no aparelho.
        case cache
        /// Acabou de chegar da rede.
        case rede
    }

    public let pessoa: Pessoa?
    public let origem: Origem?
    /// A rede ainda não respondeu.
    public let revalidando: Bool
    /// Falha da revalidação (com ou sem cache).
    public let erro: AppError?

    public init(pessoa: Pessoa?, origem: Origem?, revalidando: Bool, erro: AppError?) {
        self.pessoa = pessoa
        self.origem = origem
        self.revalidando = revalidando
        self.erro = erro
    }

    /// "Mostrando dados salvos": há cache, mas a rede falhou.
    public var mostrandoDadosSalvos: Bool { pessoa != nil && origem == .cache && erro != nil }
}

/// Carrega o perfil de um parlamentar: **cache primeiro, revalida na rede**.
///
/// Sequência emitida:
/// - com cache: `(cache, revalidando)` → `(rede)` ou `(cache, erro)` = "Mostrando dados salvos";
/// - sem cache: `(nil, revalidando)` → `(rede)` ou `(nil, erro)` = tela de erro com "Tentar de novo".
///
/// `forcarRede` (pull-to-refresh) ignora o cache HTTP na revalidação; o salvo continua aparecendo primeiro,
/// para a tela não piscar vazia. Cancelar quem consome o fluxo cancela a revalidação, sem emitir erro.
public struct ObterPerfil: Sendable {
    private let repository: any PessoaRepository

    public init(repository: any PessoaRepository) {
        self.repository = repository
    }

    public func callAsFunction(_ id: Pessoa.ID, forcarRede: Bool = false) -> AsyncStream<PerfilCarregado> {
        let repository = repository
        return AsyncStream { continuation in
            let tarefa = Task {
                let salvo = await repository.pessoaSalva(id)
                continuation.yield(PerfilCarregado(
                    pessoa: salvo, origem: salvo == nil ? nil : .cache, revalidando: true, erro: nil
                ))
                do {
                    let nova = try await repository.revalidarPessoa(id, politica: forcarRede ? .ignorarCache : .padrao)
                    continuation.yield(PerfilCarregado(pessoa: nova, origem: .rede, revalidando: false, erro: nil))
                } catch {
                    if let erro = AppError.from(error) {
                        continuation.yield(PerfilCarregado(
                            pessoa: salvo, origem: salvo == nil ? nil : .cache, revalidando: false, erro: erro
                        ))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in tarefa.cancel() }
        }
    }
}
