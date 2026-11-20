import Foundation

/// Erro que o domínio e as telas entendem. O módulo Data traduz `NetworkError`/banco para cá;
/// a View escolhe o texto localizado a partir do caso.
public enum AppError: Error, Sendable, Hashable {
    case semConexao
    case naoEncontrado
    case muitasRequisicoes(tenteEmSegundos: Int?)
    case servidorIndisponivel
    case naoAutorizado
    case dadosInvalidos
    case desconhecido

    /// Vale oferecer "Tentar de novo".
    public var permiteTentarDeNovo: Bool {
        switch self {
        case .semConexao, .muitasRequisicoes, .servidorIndisponivel, .desconhecido: true
        case .naoEncontrado, .naoAutorizado, .dadosInvalidos: false
        }
    }

    /// Normaliza o que um repositório lançou: `AppError` passa direto, cancelamento vira `nil`
    /// (a tela saiu, não mostre nada) e qualquer outra coisa vira `.desconhecido`.
    public static func from(_ error: any Error) -> AppError? {
        switch error {
        case let erro as AppError: erro
        case is CancellationError: nil
        default: .desconhecido
        }
    }
}
