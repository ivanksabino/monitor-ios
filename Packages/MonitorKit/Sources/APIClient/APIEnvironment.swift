import Foundation

/// Endereço da API v1.
public struct APIEnvironment: Sendable, Hashable {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    /// Domínio reservado (`.invalid`): ainda não há backend. Em Debug, as fixtures respondem por ele.
    public static let padrao = APIEnvironment(baseURL: URL(string: "https://api.monitorcidadao.invalid")!)
}
