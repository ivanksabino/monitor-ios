import Domain
import Foundation

/// Destino empilhável numa aba. Features navegam só por aqui (nunca importam outra feature).
public enum Route: Hashable, Sendable {
    case perfil(Pessoa.ID)
    case post(Post.ID)
    case tema(Tema.ID)
    case veiculos
}

/// Conteúdo apresentado como sheet sobre a aba.
public enum Sheet: Hashable, Sendable, Identifiable {
    /// "Alertas — em breve" do Perfil.
    case alertas(Pessoa.ID)
    case compartilharPerfil(Pessoa.ID)
    case compartilhar(Post.ID)
    case filtro

    public var id: String {
        switch self {
        case .alertas(let id): "alertas/\(id)"
        case .compartilharPerfil(let id): "compartilhar-perfil/\(id)"
        case .compartilhar(let id): "compartilhar/\(id)"
        case .filtro: "filtro"
        }
    }
}

/// Abas da barra principal, na ordem visual.
public enum AppTab: String, Hashable, Sendable, CaseIterable, Identifiable {
    case inicio
    case explorar
    case entenda
    case participe
    case voce

    public var id: String { rawValue }

    /// Identificador de teste estável (`tab_<nome>`), separado do rótulo.
    public var testID: String { "tab_\(rawValue)" }
}
