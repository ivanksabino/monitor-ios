import Foundation

/// Tela onde um evento aconteceu (nome estável, independente do título visível).
public enum AnalyticsScreen: String, Sendable, Hashable, CaseIterable {
    case inicio
    case explorar
    case entenda
    case participe
    case voce
    case perfil
    case post
}

/// Catálogo tipado de eventos. Nome e parâmetros são o contrato com o painel de analytics:
/// mudar um nome aqui é mudar o painel. Ids são opacos (strings), sem dado pessoal do usuário.
public enum AnalyticsEvent: Sendable, Hashable {
    case telaVista(AnalyticsScreen)
    case seguiu(pessoaID: String)
    case deixouDeSeguir(pessoaID: String)
    case falhaAoSeguir(pessoaID: String)
    case trocouSegmento(tela: AnalyticsScreen, segmento: String)
    case trocouSecao(tela: AnalyticsScreen, secao: String)
    case abriuExplicacao(postID: String)
    case compartilhouPerfil(pessoaID: String)
    case compartilhouPost(postID: String)
    case abriuAlertas(pessoaID: String)
    case carregouPagina(tela: AnalyticsScreen, pagina: Int)
    case erroDeRede(tela: AnalyticsScreen, codigo: String)

    /// Nome do evento em snake_case.
    public var name: String {
        switch self {
        case .telaVista: "tela_vista"
        case .seguiu: "seguiu"
        case .deixouDeSeguir: "deixou_de_seguir"
        case .falhaAoSeguir: "falha_ao_seguir"
        case .trocouSegmento: "trocou_segmento"
        case .trocouSecao: "trocou_secao"
        case .abriuExplicacao: "abriu_explicacao"
        case .compartilhouPerfil: "compartilhou_perfil"
        case .compartilhouPost: "compartilhou_post"
        case .abriuAlertas: "abriu_alertas"
        case .carregouPagina: "carregou_pagina"
        case .erroDeRede: "erro_de_rede"
        }
    }

    /// Parâmetros do evento (sempre string, para qualquer SDK aceitar).
    public var parameters: [String: String] {
        switch self {
        case .telaVista(let tela):
            ["tela": tela.rawValue]
        case .seguiu(let id), .deixouDeSeguir(let id), .falhaAoSeguir(let id),
             .compartilhouPerfil(let id), .abriuAlertas(let id):
            ["pessoa_id": id]
        case .abriuExplicacao(let id), .compartilhouPost(let id):
            ["post_id": id]
        case .trocouSegmento(let tela, let segmento):
            ["tela": tela.rawValue, "segmento": segmento]
        case .trocouSecao(let tela, let secao):
            ["tela": tela.rawValue, "secao": secao]
        case .carregouPagina(let tela, let pagina):
            ["tela": tela.rawValue, "pagina": String(pagina)]
        case .erroDeRede(let tela, let codigo):
            ["tela": tela.rawValue, "codigo": codigo]
        }
    }
}
