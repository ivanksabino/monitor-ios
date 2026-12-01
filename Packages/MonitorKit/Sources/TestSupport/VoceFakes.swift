import Domain

/// `AjustesDoAparelho` em memória (padrões do contrato 05), com o que foi gravado para o teste conferir.
@MainActor
public final class FakeAjustesDoAparelho: AjustesDoAparelho {
    public private(set) var notificacoes: [TipoNotificacao: Bool] = [:]
    public var modoDados = false
    public var tema: TemaDoApp = .auto

    public init(notificacoes: [TipoNotificacao: Bool] = [:], modoDados: Bool = false, tema: TemaDoApp = .auto) {
        self.notificacoes = notificacoes
        self.modoDados = modoDados
        self.tema = tema
    }

    public func notificacao(_ tipo: TipoNotificacao) -> Bool { notificacoes[tipo] ?? tipo.padrao }

    public func definirNotificacao(_ tipo: TipoNotificacao, ligada: Bool) { notificacoes[tipo] = ligada }

    /// Volta tudo ao padrão (o que o "Apagar dados" faz com as preferências).
    public func resetar() {
        notificacoes = [:]
        modoDados = false
        tema = .auto
    }
}

/// `ApagarDadosDoAparelho` que só conta as chamadas e zera os ajustes passados (como o App faz com `Preferences`).
@MainActor
public final class FakeApagarDados: ApagarDadosDoAparelho {
    public private(set) var chamadas = 0
    private let ajustes: FakeAjustesDoAparelho?

    public init(ajustes: FakeAjustesDoAparelho? = nil) {
        self.ajustes = ajustes
    }

    public func apagar() async {
        chamadas += 1
        ajustes?.resetar()
    }
}
