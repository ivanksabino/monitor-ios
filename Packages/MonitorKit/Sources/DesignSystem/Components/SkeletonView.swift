import SwiftUI

/// Bloco de esqueleto (retângulo arredondado neutro).
public struct SkeletonBlock: View {
    private let width: CGFloat?
    private let height: CGFloat
    private let cornerRadius: CGFloat

    public init(width: CGFloat? = nil, height: CGFloat, cornerRadius: CGFloat = DSRadius.sm) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.ds(DSColor.lineBorder))
            .frame(maxWidth: width ?? .infinity)
            .frame(width: width, height: height)
    }
}

/// Esqueleto de carregamento. **Um** elemento com label ("Carregando perfil"); os blocos ficam fora da árvore.
/// Pulsa suavemente; com **Reduzir movimento** fica parado (a11y-nativo §15).
public struct SkeletonView<Content: View>: View {
    private let accessibilityLabel: String
    private let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    public init(accessibilityLabel: String, @ViewBuilder content: () -> Content) {
        self.accessibilityLabel = accessibilityLabel
        self.content = content()
    }

    public var body: some View {
        content
            .opacity(dimmed ? 0.45 : 1)
            .onAppear { updateAnimation() }
            .onChange(of: reduceMotion) { _, _ in updateAnimation() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }

    /// Se o esqueleto anima com a preferência de movimento atual.
    public static func animates(reduceMotion: Bool) -> Bool { !reduceMotion }

    private func updateAnimation() {
        if Self.animates(reduceMotion: reduceMotion) {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dimmed = false }
        }
    }
}

#Preview("Esqueleto") {
    SkeletonView(accessibilityLabel: "Carregando perfil") {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            SkeletonBlock(height: 150, cornerRadius: 0)
            SkeletonBlock(width: 96, height: 96, cornerRadius: 48)
            SkeletonBlock(width: 220, height: 30)
            SkeletonBlock(width: 260, height: 18)
            SkeletonBlock(height: 44, cornerRadius: DSRadius.md)
        }
        .padding()
    }
    .background(Color.ds(DSColor.bgSurface))
}
