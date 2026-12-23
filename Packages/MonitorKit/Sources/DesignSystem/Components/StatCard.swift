import SwiftUI

/// Card de número + legenda ("92%" / "de presença"). **Um** elemento de acessibilidade com label humano
/// ("92% de presença", "112 mil reais da cota em 2027"), nunca "92%" e "de presença" separados (a11y-nativo §3).
public struct StatCard: View {
    private let value: String
    private let caption: String
    private let accessibilityLabel: String

    /// - Parameters:
    ///   - value: número visual ("R$ 112 mil").
    ///   - caption: legenda visual ("da cota em 2027").
    ///   - accessibilityLabel: frase humana; `nil` usa "valor legenda". Passe um quando o valor visual for
    ///     técnico ("R$ 112 mil" → "112 mil reais da cota em 2027").
    public init(value: String, caption: String, accessibilityLabel: String? = nil) {
        self.value = value
        self.caption = caption
        self.accessibilityLabel = accessibilityLabel ?? Self.defaultAccessibilityLabel(value: value, caption: caption)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            Text(verbatim: value)
                .dsFont(.stat)
                .foregroundStyle(Color.ds(DSColor.textInk))
            Text(verbatim: caption)
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 14)
        .padding(.vertical, DSSpace.md)
        .background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                .strokeBorder(Color.ds(DSColor.lineBorder), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }

    public static func defaultAccessibilityLabel(value: String, caption: String) -> String {
        L10n.tr("stat.label \(value) \(caption)")
    }
}

#Preview("StatCard em grade") {
    ScrollView {
        AdaptiveGrid {
            StatCard(value: "92%", caption: "de presença")
            StatCard(value: "14", caption: "projetos apresentados")
            StatCard(value: FormatoDinheiro.compacto(centavos: 11_234_018), caption: "da cota em 2027",
                     accessibilityLabel: "\(FormatoDinheiro.porExtenso(centavos: 11_234_018)) da cota em 2027")
            StatCard(value: FormatoDinheiro.compacto(centavos: 840_000_000), caption: "em emendas empenhadas",
                     accessibilityLabel: "\(FormatoDinheiro.porExtenso(centavos: 840_000_000)) em emendas empenhadas")
        }
        .padding()
    }
    .background(Color.ds(DSColor.bgCanvas))
}

#Preview("StatCard — AX3 (1 coluna)") {
    ScrollView {
        AdaptiveGrid {
            StatCard(value: "92%", caption: "de presença")
            StatCard(value: "14", caption: "projetos apresentados")
        }
        .padding()
    }
    .background(Color.ds(DSColor.bgCanvas))
    .environment(\.dynamicTypeSize, .accessibility3)
}
