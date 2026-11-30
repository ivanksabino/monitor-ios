import DesignSystem
import Domain
import Foundation

/// Card de um poder pronto para a tela: só os blocos que esta versão sabe desenhar (tipo desconhecido fica de fora)
/// e o link só quando o destino é conhecido.
public struct CartaoDoPoder: Sendable, Hashable, Identifiable {
    public let poder: Poder
    public let nome: String
    public let quem: String
    public let existe: Bool
    /// Blocos conhecidos, na ordem do servidor.
    public let blocos: [BlocoPoder]
    /// Texto do link para o Explorar (`nil` = sem link).
    public let linkExplorar: String?

    public var id: Poder { poder }

    /// Fora da caixa `bg/canvas`: "Faz" e "Não faz".
    public var blocosAbertos: [BlocoPoder] { blocos.filter { $0.tipo == .faz || $0.tipo == .naoFaz } }
    /// Dentro da caixa `bg/canvas`: "Tem o dever de" e "Você pode".
    public var blocosNaCaixa: [BlocoPoder] { blocos.filter { $0.tipo == .deve || $0.tipo == .vocePode } }

    public init(_ conteudo: ConteudoPoder) {
        poder = conteudo.poder
        nome = conteudo.nome
        quem = conteudo.quem
        existe = conteudo.existe
        blocos = conteudo.blocos.filter(\.tipo.conhecido)
        linkExplorar = conteudo.link.flatMap { $0.destino == .explorar ? $0.texto : nil }
    }
}

/// Textos montados da aba Entenda (visíveis e falados). Ficam fora da View para os testes conferirem sem renderizar.
enum EntendaTextos {
    /// Rótulo do segmentado: "Federal", "Estadual", "Municipal".
    static func esfera(_ esfera: Esfera) -> String {
        switch esfera {
        case .federal: L10n.tr("entenda.esfera.federal")
        case .estadual: L10n.tr("entenda.esfera.estadual")
        case .municipal: L10n.tr("entenda.esfera.municipal")
        }
    }

    /// **Onde** da linha de contexto. Estadual: o nome da UF do Explorar ("Paraíba"); sem UF, "Seu estado".
    /// Federal e municipal: o `onde` do servidor, ou o padrão ("Brasil", "Sua cidade") se faltar.
    static func onde(_ esfera: Esfera, conteudo: ConteudoEsfera?, uf: String?) -> String {
        switch esfera {
        case .estadual:
            if let uf { return FormatoParlamentar.uf(uf) }
            return L10n.tr("entenda.onde.estadual")
        case .federal:
            return naoVazio(conteudo?.onde) ?? L10n.tr("entenda.onde.federal")
        case .municipal:
            return naoVazio(conteudo?.onde) ?? L10n.tr("entenda.onde.municipal")
        }
    }

    /// "Paraíba." (em negrito na tela).
    static func ondeComPonto(_ onde: String) -> String { L10n.tr("entenda.contexto.onde \(onde)") }

    /// A linha de contexto inteira, um elemento só: "Paraíba. Aqui é para entender e saber onde cobrar. …".
    static func contexto(onde: String, nota: String) -> String {
        nota.isEmpty ? ondeComPonto(onde) : L10n.tr("entenda.contexto.label \(ondeComPonto(onde)) \(nota)")
    }

    /// Overline do card: "Executivo" (a tela mostra em caixa alta).
    static func poder(_ poder: Poder) -> String {
        switch poder {
        case .executivo: L10n.tr("entenda.poder.executivo")
        case .legislativo: L10n.tr("entenda.poder.legislativo")
        case .judiciario: L10n.tr("entenda.poder.judiciario")
        }
    }

    /// Letra do quadrado decorativo ("E", "L", "J").
    static func letra(_ poder: Poder) -> String {
        String(self.poder(poder).prefix(1)).uppercased(with: Locale(identifier: "pt_BR"))
    }

    /// Cabeçalho h2 do card, overline + nome num só: "Executivo: Presidência da República".
    static func cabecalho(_ cartao: CartaoDoPoder) -> String {
        L10n.tr("entenda.poder.cabecalho \(poder(cartao.poder)) \(cartao.nome)")
    }

    /// Rótulo do bloco ("Faz", "Não faz", "Tem o dever de", "Você pode"). A tela mostra em caixa alta, o leitor
    /// ouve o texto normal (não soletrado).
    static func rotulo(_ tipo: BlocoPoder.Tipo) -> String {
        switch tipo {
        case .faz: L10n.tr("entenda.bloco.faz")
        case .naoFaz: L10n.tr("entenda.bloco.nao_faz")
        case .deve: L10n.tr("entenda.bloco.deve")
        case .vocePode: L10n.tr("entenda.bloco.voce_pode")
        case .desconhecido(let texto): texto
        }
    }

    /// Bloco como um elemento: "Faz: Executa as políticas nacionais…".
    static func bloco(_ bloco: BlocoPoder) -> String {
        L10n.tr("entenda.bloco.label \(rotulo(bloco.tipo)) \(bloco.texto)")
    }

    /// "Mito ou verdade?" (overline do card escuro).
    static var mitoOverline: String { L10n.tr("entenda.mito.overline") }

    /// Cabeçalho h2 do mito, overline + pergunta num só: "Mito ou verdade? Vereador pode tapar o buraco da minha rua?".
    static func mito(_ mito: Mito) -> String {
        L10n.tr("entenda.mito.cabecalho \(mitoOverline) \(mito.pergunta)")
    }

    private static func naoVazio(_ texto: String?) -> String? {
        guard let texto, !texto.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return texto
    }
}

/// Textos da página de leitura.
enum LeituraTextos {
    /// Nome do link externo do rodapé (contrato 04): "Abre fora do app: Constituição Federal".
    static func fonte(_ texto: String) -> String { L10n.tr("leitura.fonte.label \(texto)") }

    /// "Atualizado em 12 de março de 2027".
    static func atualizado(_ data: Date) -> String { L10n.tr("leitura.atualizado \(FormatoData.longa(data))") }
}
