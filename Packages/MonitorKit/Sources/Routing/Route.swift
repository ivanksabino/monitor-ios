import Domain
import Foundation

/// Seção (chip) do Perfil com que a tela abre. Fica no Routing porque a rota e o deep link a carregam e o
/// Routing não importa a feature; o `PerfilViewModel.Secao` é este mesmo tipo.
public enum PerfilSecao: String, Hashable, Sendable, CaseIterable {
    case posts
    case sobre
    case atuacao
    case dinheiro
    case votos
    case imprensa
}

/// Destino empilhável numa aba. Features navegam só por aqui (nunca importam outra feature).
public enum Route: Hashable, Sendable {
    /// Perfil aberto na seção `secao` (deep link `monitorcidadao://perfil/{id}/dinheiro`). O dedupe do push
    /// (D-10) compara a rota inteira, seção inclusive.
    case perfil(Pessoa.ID, secao: PerfilSecao = .posts)
    case post(Post.ID)
    case tema(Tema.ID)
    case veiculos
    /// Lista completa da bancada federal de uma UF numa casa (Explorar → "Ver os 12 deputados da Paraíba").
    /// `uf` em maiúsculas (`"PB"`).
    case bancada(uf: String, casa: Casa)
    /// Tela "Em breve" com o título recebido (temas e listas do Explorar, F1.5).
    case emBreve(titulo: String)
    /// Página de leitura "Para saber mais" do Entenda (`GET /v1/entenda/leituras/{id}`).
    case leitura(id: String)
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
public enum Tab: String, Hashable, Sendable, CaseIterable, Identifiable {
    case inicio
    case explorar
    case entenda
    case participe
    case voce

    public var id: String { rawValue }

    /// Identificador de teste estável (`tab_<nome>`), separado do rótulo.
    public var testID: String { "tab_\(rawValue)" }
}
