import SwiftUI

/// Avatar de iniciais. **Decorativo** (a11y-nativo §8): o nome da pessoa já está ao lado, então sai da árvore.
public struct InitialsAvatar: View {
    private let iniciais: String
    private let size: CGFloat
    private let borderWidth: CGFloat

    /// - Parameters:
    ///   - size: diâmetro (96 no Perfil, 44 em listas). Fica fixo: as iniciais encolhem para caber.
    ///   - borderWidth: borda `bg/surface` (4 no Perfil, sobre a capa).
    public init(_ iniciais: String, size: CGFloat, borderWidth: CGFloat = 0) {
        self.iniciais = iniciais
        self.size = size
        self.borderWidth = borderWidth
    }

    public var body: some View {
        Text(verbatim: iniciais)
            .font(.custom(DSFonts.Name.serifBold, fixedSize: size * 0.38))
            .foregroundStyle(Color.ds(DSColor.avatarInk))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(width: size, height: size)
            .background(Color.ds(DSColor.avatarBg), in: Circle())
            .overlay {
                if borderWidth > 0 {
                    Circle().strokeBorder(Color.ds(DSColor.bgSurface), lineWidth: borderWidth)
                }
            }
            .accessibilityHidden(true)
    }
}

#Preview("Avatar") {
    HStack(spacing: DSSpace.lg) {
        InitialsAvatar("AR", size: 96, borderWidth: 4)
        InitialsAvatar("CM", size: 44)
    }
    .padding()
    .background(Color.ds(DSColor.bgCanvas))
}
