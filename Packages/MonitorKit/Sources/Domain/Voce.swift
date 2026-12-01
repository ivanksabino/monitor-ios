import Foundation

/// Tema visual do app (aba Você → Tema; `Preferences.tema`, D-37). `auto` segue o aparelho; `claro` e `escuro`
/// vencem o ajuste do aparelho no app todo.
public enum TemaDoApp: String, Sendable, Hashable, CaseIterable, Codable {
    case auto
    case claro
    case escuro
}

/// Avisos que a aba Você deixa ligar ou desligar. No MVP **só a escolha** fica salva (o push chega no backend B5).
public enum TipoNotificacao: String, Sendable, Hashable, CaseIterable {
    /// "Votos de quem eu sigo" (ligado por padrão).
    case votos
    /// "Gastos acima de R$ 10 mil" (ligado por padrão).
    case gastos
    /// "Resumo da semana" (desligado por padrão).
    case resumo

    /// Valor de quem nunca mexeu (telas/05-voce.md § Notificações).
    public var padrao: Bool { self != .resumo }
}

/// Escolhas **deste aparelho** mostradas na aba Você (telas/05-voce.md). O App implementa sobre `Preferences`
/// (`notif_votos`, `notif_gastos`, `notif_resumo`, `modo_dados`, `tema`); quem muda o tema aqui muda o app todo
/// na hora (a raiz observa a implementação concreta).
@MainActor
public protocol AjustesDoAparelho: AnyObject {
    func notificacao(_ tipo: TipoNotificacao) -> Bool
    func definirNotificacao(_ tipo: TipoNotificacao, ligada: Bool)
    /// Perfil abre já no segmento "Em números" (se a flag deixar). Padrão desligado.
    var modoDados: Bool { get set }
    var tema: TemaDoApp { get set }
}

/// "Apagar dados deste aparelho" (D-37): cache do banco (conteúdo, bancada, perfil, posts, dinheiro), imagens em
/// cache e `Preferences` (UF do Explorar, notificações, modo dados, tema → `auto`). **Não** mexe em quem você segue
/// (tabela `seguido` e fila de envio) nem nas chaves de Debug.
@MainActor
public protocol ApagarDadosDoAparelho: AnyObject {
    func apagar() async
}
