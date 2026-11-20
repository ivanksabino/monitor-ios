import Domain
import Foundation

/// Deep link já resolvido: em qual aba abrir e qual pilha montar (`stack`, mesmo nome do Android).
public struct DeepLink: Hashable, Sendable {
    public static let scheme = "monitorcidadao"

    public let tab: AppTab
    public let stack: [Route]

    public init(tab: AppTab, stack: [Route]) {
        self.tab = tab
        self.stack = stack
    }

    /// Interpreta `monitorcidadao://<destino>/<id>`.
    /// - `monitorcidadao://perfil/{id}` → aba Início, `[.perfil(id)]`.
    /// - `monitorcidadao://post/{id}` → aba Início, `[.post(id)]`.
    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host()?.lowercased() else { return nil }
        let components = url.pathComponents.filter { $0 != "/" }
        guard components.count == 1, let rawID = components.first?.removingPercentEncoding, !rawID.isEmpty else {
            return nil
        }
        switch host {
        case "perfil": self.init(tab: .inicio, stack: [.perfil(Pessoa.ID(rawID))])
        case "post": self.init(tab: .inicio, stack: [.post(Post.ID(rawID))])
        default: return nil
        }
    }
}
