import Foundation

/// Corpo de erro da API: `{ "erro": { "codigo": "...", "mensagem": "..." } }`.
public struct APIErrorBody: Sendable, Equatable, Decodable {
    public let codigo: String
    public let mensagem: String

    public init(codigo: String, mensagem: String) {
        self.codigo = codigo
        self.mensagem = mensagem
    }

    private struct Envelope: Decodable { let erro: APIErrorBody }

    /// Decodifica o envelope de erro; devolve `nil` se o corpo não seguir o contrato.
    public static func decode(from data: Data) -> APIErrorBody? {
        guard !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(Envelope.self, from: data).erro
    }
}

/// Falha HTTP com status fora de 2xx.
public struct HTTPFailure: Sendable, Equatable {
    public let status: Int
    public let erro: APIErrorBody?
    /// Valor de `Retry-After` em segundos, quando o servidor mandou.
    public let retryAfter: TimeInterval?

    public init(status: Int, erro: APIErrorBody? = nil, retryAfter: TimeInterval? = nil) {
        self.status = status
        self.erro = erro
        self.retryAfter = retryAfter
    }
}

/// Erro tipado da camada de rede. Toda falha de `HTTPClient.send` chega como um destes casos.
public enum NetworkError: Error, Sendable, Equatable {
    /// Sem conexão com a internet (ou ela caiu no meio).
    case semRede
    /// O servidor não respondeu a tempo.
    case timeout
    /// Resposta com status fora de 2xx.
    case http(HTTPFailure)
    /// O corpo não bate com o tipo esperado.
    case decodificacao(String)
    /// A chamada foi cancelada (a tela saiu, o `.task` foi cancelado).
    case cancelado
    /// O servidor não passou na validação de confiança (pinning, certificado inválido).
    case segurancaTransporte
    /// Não foi possível montar a URL do endpoint.
    case urlInvalida(String)
    /// Outra falha de transporte, com a descrição original.
    case transporte(String)

    /// Converte qualquer erro vindo do transporte ou da cadeia para um `NetworkError`.
    public static func from(_ error: any Error) -> NetworkError {
        if let networkError = error as? NetworkError { return networkError }
        if error is CancellationError { return .cancelado }
        if let urlError = error as? URLError { return from(urlError) }
        if error is DecodingError { return .decodificacao(String(describing: error)) }
        return .transporte(String(describing: error))
    }

    static func from(_ error: URLError) -> NetworkError {
        switch error.code {
        case .cancelled:
            return .cancelado
        case .timedOut:
            return .timeout
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .internationalRoamingOff, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return .semRede
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
             .secureConnectionFailed, .clientCertificateRejected, .clientCertificateRequired:
            return .segurancaTransporte
        default:
            return .transporte(error.localizedDescription)
        }
    }

    /// Falha que pode passar se repetida, já mapeada.
    /// `.transporte` não entra: é o caso genérico (URL inválida, redirect demais, erro de interceptador...).
    var isTransient: Bool {
        switch self {
        case .semRede, .timeout: true
        default: false
        }
    }

    /// Códigos de `URLError` que valem nova tentativa: a rede oscilou, não é falha determinística.
    static let transientURLErrorCodes: Set<URLError.Code> = [
        .networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet, .dnsLookupFailed,
    ]

    /// Decide pela falha **original** (usada pelo `RetryInterceptor`): `URLError` só nos códigos transitórios,
    /// `NetworkError` só em sem rede/timeout, e qualquer outro erro (interceptador, renovação de token) não repete.
    static func isTransient(_ error: any Error) -> Bool {
        if let urlError = error as? URLError { return transientURLErrorCodes.contains(urlError.code) }
        if let networkError = error as? NetworkError { return networkError.isTransient }
        return false
    }
}
