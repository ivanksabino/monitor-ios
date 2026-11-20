import SwiftUI

/// Grade que reflui (a11y-nativo §13): `columns` colunas no tamanho normal, **1 coluna** em tamanhos
/// de acessibilidade (AX1–AX5). A ordem de leitura segue a ordem dos filhos.
public struct AdaptiveGrid<Content: View>: View {
    private let columns: Int
    private let spacing: CGFloat
    private let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(columns: Int = 2, spacing: CGFloat = DSSpace.sm, @ViewBuilder content: () -> Content) {
        self.columns = columns
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        let count = Self.columnCount(preferred: columns, for: dynamicTypeSize)
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: count),
            alignment: .leading,
            spacing: spacing
        ) {
            content
        }
    }

    /// Quantas colunas usar neste tamanho de texto.
    public static func columnCount(preferred: Int, for size: DynamicTypeSize) -> Int {
        size.isAccessibilitySize ? 1 : max(1, preferred)
    }
}

/// Linha horizontal que vira coluna quando não cabe ou em tamanho de acessibilidade
/// (ex.: botões Seguir + Alertas, chave/valor).
public struct AdaptiveStack<Content: View>: View {
    private let spacing: CGFloat
    private let horizontalAlignment: HorizontalAlignment
    private let verticalAlignment: VerticalAlignment
    private let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        spacing: CGFloat = DSSpace.sm,
        horizontalAlignment: HorizontalAlignment = .leading,
        verticalAlignment: VerticalAlignment = .center,
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.content = content()
    }

    public var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: horizontalAlignment, spacing: spacing) { content }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: verticalAlignment, spacing: spacing) { content }
                VStack(alignment: horizontalAlignment, spacing: spacing) { content }
            }
        }
    }
}
