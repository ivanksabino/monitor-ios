import Domain
import Foundation

/// Deep link já resolvido: em qual aba abrir e qual pilha montar (`stack`, mesmo nome do Android).
public struct DeepLink: Hashable, Sendable {
    public static let scheme = "monitorcidadao"

    public let tab: Tab
    public let stack: [Route]

    public init(tab: Tab, stack: [Route]) {
        self.tab = tab
        self.stack = stack
    }

    /// Interpreta `monitorcidadao://<destino>[/…]`.
    /// - `monitorcidadao://perfil/{id}` → aba Início, `[.perfil(id)]`.
    /// - `monitorcidadao://perfil/{id}/dinheiro` → aba Início, `[.perfil(id, secao: .dinheiro)]`; seção desconhecida
    ///   (`/perfil/{id}/xyz`) abre o Perfil em Posts.
    /// - `monitorcidadao://post/{id}` → aba Início, `[.post(id)]`.
    /// - `monitorcidadao://explorar` → aba Explorar na raiz.
    /// - `monitorcidadao://explorar/bancada/{uf}/{casa}` → aba Explorar, `[.bancada(uf:casa:)]`. UF fora das 27 ou casa
    ///   desconhecida (ou qualquer outro caminho em `explorar`) → só seleciona a aba.
    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host()?.lowercased() else { return nil }
        let components = url.pathComponents.filter { $0 != "/" }.compactMap { $0.removingPercentEncoding }
        if host == "explorar" {
            self.init(explorar: components)
            return
        }
        guard (1...2).contains(components.count), let rawID = components.first, !rawID.isEmpty else {
            return nil
        }
        switch host {
        case "perfil":
            let secao = components.count == 2 ? PerfilSecao(rawValue: components[1].lowercased()) ?? .posts : .posts
            self.init(tab: .inicio, stack: [.perfil(Pessoa.ID(rawID), secao: secao)])
        case "post" where components.count == 1:
            self.init(tab: .inicio, stack: [.post(Post.ID(rawID))])
        default:
            return nil
        }
    }

    private init(explorar components: [String]) {
        if components.count == 3, components[0].lowercased() == "bancada",
           let uf = UnidadeFederativa.sigla(components[1]),
           let casa = Casa(rawValue: components[2].lowercased()) {
            self.init(tab: .explorar, stack: [.bancada(uf: uf, casa: casa)])
        } else {
            self.init(tab: .explorar, stack: [])
        }
    }
}
