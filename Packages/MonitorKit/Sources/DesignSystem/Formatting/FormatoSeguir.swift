import Foundation

/// Textos de Seguir compartilhados pelo Perfil (toque recusado) e pelo App (reenvio da fila recusado).
/// Um lugar só, para as duas pontas falarem a mesma frase.
public enum FormatoSeguir {
    /// Anúncio quando o servidor recusa e o estado volta:
    /// "Não foi possível seguir Ana Ribeiro. Tente de novo." (ou "deixar de seguir").
    /// - Parameter queriaSeguir: o pedido que falhou (`true` = seguir, `false` = deixar de seguir).
    public static func mensagemDeReversao(nome: String, queriaSeguir: Bool) -> String {
        queriaSeguir
            ? L10n.tr("seguir.reversao.seguir \(nome)")
            : L10n.tr("seguir.reversao.deixar_de_seguir \(nome)")
    }
}
