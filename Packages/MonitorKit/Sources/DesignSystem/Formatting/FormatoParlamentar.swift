import Foundation

/// Textos de identificação de um parlamentar ("Deputada federal · PEX · Paraíba").
///
/// O DesignSystem não conhece o `Domain`: recebe os valores do contrato (`cargo` em snake_case, `uf` em sigla).
public enum FormatoParlamentar {
    /// "deputada_federal" → "Deputada federal". Cargo fora do catálogo aparece como chegou.
    public static func cargo(_ valorDoContrato: String) -> String {
        switch valorDoContrato {
        case "deputada_federal": L10n.tr("cargo.deputada_federal")
        case "deputado_federal": L10n.tr("cargo.deputado_federal")
        case "senadora": L10n.tr("cargo.senadora")
        case "senador": L10n.tr("cargo.senador")
        default: valorDoContrato
        }
    }

    /// "PB" → "Paraíba". Sigla desconhecida aparece como chegou.
    public static func uf(_ sigla: String) -> String {
        let chave = "uf.\(sigla.lowercased())"
        let nome = String(localized: String.LocalizationValue(chave), bundle: .module, locale: .ptBR)
        return nome == chave ? sigla : nome
    }

    /// "PB" → "da Paraíba", "PE" → "de Pernambuco", "CE" → "do Ceará" (artigo de cada estado).
    /// Sigla desconhecida → "de <sigla>".
    public static func ufComPreposicao(_ sigla: String) -> String {
        let chave = "uf.de.\(sigla.lowercased())"
        let texto = String(localized: String.LocalizationValue(chave), bundle: .module, locale: .ptBR)
        return texto == chave ? L10n.tr("uf.de.desconhecida \(sigla)") : texto
    }

    /// Visível: "Deputada federal · PEX · Paraíba".
    public static func subtitulo(cargo: String, partido: String, uf sigla: String) -> String {
        L10n.tr("parlamentar.subtitulo \(Self.cargo(cargo)) \(partido) \(uf(sigla))")
    }

    /// Falado: "Deputada federal, PEX, Paraíba" (o leitor não lê os pontos médios).
    public static func subtituloFalado(cargo: String, partido: String, uf sigla: String) -> String {
        L10n.tr("parlamentar.subtitulo.label \(Self.cargo(cargo)) \(partido) \(uf(sigla))")
    }

    /// Nome acessível de uma linha de lista: "Ana Ribeiro, Deputada federal, PEX, Paraíba".
    public static func label(nome: String, cargo: String, partido: String, uf sigla: String) -> String {
        L10n.tr("parlamentar.label \(nome) \(subtituloFalado(cargo: cargo, partido: partido, uf: sigla))")
    }
}
