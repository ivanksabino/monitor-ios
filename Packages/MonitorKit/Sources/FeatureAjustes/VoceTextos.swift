import Domain
import Foundation

/// Textos montados da aba Você (visíveis e falados). Ficam fora da View para os testes conferirem sem renderizar.
enum VoceTextos {
    /// Rótulo ao lado do número: "pessoa que você segue" / "pessoas que você segue" (o número fica em serifa).
    /// Sem o número no texto, o catálogo não aceita variação de plural: duas chaves (1 × o resto, como no pt-BR).
    static func seguindoRotulo(_ total: Int) -> String {
        total == 1 ? L10n.tr("voce.seguindo.rotulo.uma") : L10n.tr("voce.seguindo.rotulo.varias")
    }

    /// Nome do botão: "3 pessoas que você segue", "1 pessoa que você segue", "0 pessoas que você segue".
    static func seguindo(_ total: Int) -> String { L10n.tr("voce.seguindo.label \(total)") }

    /// Título visível do interruptor ("Gastos acima de R$ 10 mil").
    static func titulo(_ tipo: TipoNotificacao) -> String {
        switch tipo {
        case .votos: L10n.tr("voce.notif.votos.titulo")
        case .gastos: L10n.tr("voce.notif.gastos.titulo")
        case .resumo: L10n.tr("voce.notif.resumo.titulo")
        }
    }

    static func subtitulo(_ tipo: TipoNotificacao) -> String {
        switch tipo {
        case .votos: L10n.tr("voce.notif.votos.subtitulo")
        case .gastos: L10n.tr("voce.notif.gastos.subtitulo")
        case .resumo: L10n.tr("voce.notif.resumo.subtitulo")
        }
    }

    /// Nome falado do interruptor, título e subtítulo juntos, com "R$ 10 mil" por extenso ("10 mil reais").
    /// Fixo: o estado ligado/desligado vai na semântica, nunca aqui (a11y §6).
    static func nome(_ tipo: TipoNotificacao) -> String {
        switch tipo {
        case .votos: L10n.tr("voce.notif.votos.label")
        case .gastos: L10n.tr("voce.notif.gastos.label")
        case .resumo: L10n.tr("voce.notif.resumo.label")
        }
    }

    /// Valor do botão "Tema" e rótulo de cada opção da sheet: "Automático", "Claro", "Escuro".
    static func tema(_ tema: TemaDoApp) -> String {
        switch tema {
        case .auto: L10n.tr("voce.tema.auto")
        case .claro: L10n.tr("voce.tema.claro")
        case .escuro: L10n.tr("voce.tema.escuro")
        }
    }

    /// Título da linha do "Sobre" ("Fontes e metodologia", "Como usamos IA nos posts").
    static func leitura(_ id: String) -> String {
        switch id {
        case "fontes-e-metodologia": L10n.tr("voce.sobre.fontes")
        case "como-usamos-ia": L10n.tr("voce.sobre.ia")
        default: id
        }
    }

    /// Rodapé visível: "Versão 1.0 (42)".
    static func versao(_ versao: String, build: String) -> String { L10n.tr("voce.versao \(versao) \(build)") }

    /// Rodapé falado: "Versão 1.0, build 42".
    static func versaoFalada(_ versao: String, build: String) -> String { L10n.tr("voce.versao.label \(versao) \(build)") }
}
