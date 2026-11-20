import APIClient
import Domain

extension AppError {
    /// Tradução de falha de rede para o erro que o domínio e as telas entendem.
    ///
    /// `cancelado` não vira erro de tela: quem chama trata `nil` como "a tela saiu, não mostre nada".
    public init?(_ error: NetworkError) {
        switch error {
        case .cancelado:
            return nil
        case .semRede, .timeout:
            self = .semConexao
        case .http(let falha):
            self = Self.fromHTTP(falha)
        case .decodificacao:
            self = .dadosInvalidos
        case .segurancaTransporte, .urlInvalida, .transporte:
            self = .desconhecido
        }
    }

    private static func fromHTTP(_ falha: HTTPFailure) -> AppError {
        switch falha.status {
        case 401, 403: .naoAutorizado
        case 404, 410: .naoEncontrado
        case 429: .muitasRequisicoes(tenteEmSegundos: falha.retryAfter.map { Int($0.rounded(.up)) })
        case 500...599: .servidorIndisponivel
        default: .desconhecido
        }
    }
}
