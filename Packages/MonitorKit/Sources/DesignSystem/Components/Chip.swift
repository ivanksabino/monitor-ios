import SwiftUI

/// Tom de um chip (mesmo nome do Android: `ChipTone`).
public enum ChipTone: Sendable, Hashable {
    /// Texto `text/body` sobre `bg/canvas`.
    case neutral
    /// Texto `accent` sobre `bg/canvas` (ex.: "Em exercício", "Votou").
    case accent
    /// Texto `signal/gasto` sobre `signal/gasto-bg` (ex.: "Gastou").
    case gasto

    /// Cor do texto (par texto/fundo medido em `TokensTests`).
    public var foreground: ColorToken {
        switch self {
        case .neutral: DSColor.textBody
        case .accent: DSColor.accent
        case .gasto: DSColor.signalGasto
        }
    }

    /// Cor de fundo do chip.
    public var background: ColorToken {
        self == .gasto ? DSColor.signalGastoBg : DSColor.bgCanvas
    }
}

/// Chip de status (não interativo). Para chips tocáveis use `SectionTabs`.
public struct Chip: View {
    /// Peso do texto: `.semibold` (padrão, 12/600) ou `.bold` (12/700, chip de tipo no card de post).
    public enum Weight: Sendable, Hashable {
        case semibold
        case bold
    }

    private let text: String
    private let tone: ChipTone
    private let weight: Weight

    public init(_ text: String, tone: ChipTone = .neutral, weight: Weight = .semibold) {
        self.text = text
        self.tone = tone
        self.weight = weight
    }

    public var body: some View {
        Text(verbatim: text)
            .dsFont(weight == .bold ? .chipBold : .chip)
            .foregroundStyle(Color.ds(tone.foreground))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, DSSpace.chipHorizontal)
            .padding(.vertical, DSSpace.xs)
            .background(Color.ds(tone.background), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
    }
}

/// Um chip de um `StatusChipsGroup` (mesmo nome do Android: `ChipModel`).
public struct ChipModel: Sendable, Hashable {
    public let text: String
    public let tone: ChipTone

    public init(_ text: String, tone: ChipTone = .neutral) {
        self.text = text
        self.tone = tone
    }
}

/// Chips de status lado a lado ("Em exercício · Mandato 2027–2031 · 1º mandato") como **um** elemento
/// de acessibilidade com o texto completo (a11y-nativo §3). Quebra linha quando não cabe.
public struct StatusChipsGroup: View {
    private let chips: [ChipModel]

    public init(_ chips: [ChipModel]) {
        self.chips = chips
    }

    public var body: some View {
        FlowLayout(spacing: DSSpace.chipGap) {
            // Id pela posição: dois chips com o mesmo texto não colidem.
            ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                Chip(chip.text, tone: chip.tone)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.accessibilityLabel(for: chips)))
    }

    /// "Em exercício, Mandato 2027–2031, 1º mandato" (vírgula = pausa na fala).
    public static func accessibilityLabel(for chips: [ChipModel]) -> String {
        chips.map(\.text).joined(separator: L10n.tr("lista.separador"))
    }
}

/// Layout que quebra linha (chips, tags). Mantém a ordem de leitura = ordem visual.
public struct FlowLayout: Layout {
    private let spacing: CGFloat

    public init(spacing: CGFloat = DSSpace.sm) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for (index, size) in zip(row.indices, row.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            // Item maior que a linha (fonte enorme) ocupa a largura toda e quebra o próprio texto.
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > maxWidth {
                size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
            current.sizes.append(size)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

#Preview("Chips") {
    VStack(alignment: .leading, spacing: DSSpace.md) {
        StatusChipsGroup([
            ChipModel("Em exercício", tone: .accent),
            ChipModel("Mandato 2027–2031"),
            ChipModel("1º mandato"),
        ])
        HStack {
            Chip("Apresentou projeto")
            Chip("Votou", tone: .accent)
            Chip("Gastou", tone: .gasto)
        }
    }
    .padding()
    .background(Color.ds(DSColor.bgSurface))
}
