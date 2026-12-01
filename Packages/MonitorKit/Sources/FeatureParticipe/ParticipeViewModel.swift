import Analytics
import Foundation
import Observation

/// Canal oficial do "Mais jeitos de agir" (telas/06-participe.md). URLs numa constante: a tela é estática no MVP.
public enum LinkParticipe: String, Sendable, Hashable, CaseIterable {
    /// "Opinar na enquete oficial da Câmara".
    case camara
    /// "Propor uma ideia de lei" (e-Cidadania do Senado).
    case senado

    public var url: URL {
        switch self {
        case .camara: Self.urlCamara
        case .senado: Self.urlSenado
        }
    }

    /// Parâmetro `destino` do `abriu_link_externo`.
    public var destino: String {
        switch self {
        case .camara: "camara_enquete"
        case .senado: "senado_ecidadania"
        }
    }

    // Literais fixos e válidos (o teste confere): `URL(string:)` não falha com eles.
    private static let urlCamara = URL(string: "https://www.camara.leg.br/")!
    private static let urlSenado = URL(string: "https://www12.senado.leg.br/ecidadania")!
}

/// Aba Participe (telas/06-participe.md), "Em breve" no MVP: sem API, sem carregando/erro. Fluxo em mão única
/// (`state` + `send(action)`); abrir um link é **efeito** que a View executa (`openURL`), como o "Ver as notas"
/// do Dinheiro.
@MainActor @Observable
public final class ParticipeViewModel {
    public enum Action: Sendable, Equatable {
        case apareceu
        case tocouLink(LinkParticipe)
    }

    /// Efeito de uma ação que a View executa.
    public enum Efeito: Sendable, Equatable {
        /// Abrir no navegador do sistema (`openURL`).
        case abrirNoNavegador(URL)
    }

    /// Canal de efeitos: fila que a View executa e esvazia com `consumirEfeitos()`.
    public private(set) var efeitos: [Efeito] = []

    @ObservationIgnored private let analytics: Analytics

    public init(analytics: Analytics) {
        self.analytics = analytics
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            analytics.track(.telaVista(.participe))
        case .tocouLink(let link):
            analytics.track(.abriuLinkExterno(pessoaID: nil, destino: link.destino))
            efeitos.append(.abrirNoNavegador(link.url))
        }
    }

    /// Entrega e esvazia os efeitos pendentes (a View chama ao ver a fila mudar).
    public func consumirEfeitos() -> [Efeito] {
        defer { efeitos = [] }
        return efeitos
    }
}
