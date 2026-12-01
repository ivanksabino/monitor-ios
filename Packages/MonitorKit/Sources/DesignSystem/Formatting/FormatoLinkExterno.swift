import Foundation

/// Nome falado de link que sai do app (D-33): texto visível **primeiro** (WCAG 2.5.3, Controle por Voz) e o aviso
/// no fim. Um lugar só para a leitura do Entenda, o "Ver as notas" do Dinheiro e os links do Participe.
public enum FormatoLinkExterno {
    /// "Constituição Federal. Abre fora do app".
    public static func nome(_ texto: String) -> String { L10n.tr("link.externo.nome \(texto)") }
}
