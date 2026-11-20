import SwiftUI

/// Nível de título para a navegação por títulos (rotor "Títulos", a11y-nativo §2).
/// h1 = título da tela, h2 = seção, h3 = item com título próprio.
public enum HeadingLevel: Int, Sendable, CaseIterable {
    case h1 = 1, h2, h3

    var accessibilityLevel: AccessibilityHeadingLevel {
        switch self {
        case .h1: .h1
        case .h2: .h2
        case .h3: .h3
        }
    }
}

extension View {
    /// Marca como cabeçalho com nível (`.isHeader` + `.accessibilityHeading`). Sem foco forçado.
    public func heading(_ level: HeadingLevel) -> some View {
        accessibilityAddTraits(.isHeader)
            .accessibilityHeading(level.accessibilityLevel)
    }
}

/// Cabeçalho de seção com nível de título. Toda seção visual relevante tem um, mesmo que visualmente
/// seja um rótulo pequeno (estilo `.overline`): continua aparecendo no rotor.
public struct SectionHeader: View {
    private let title: String
    private let level: HeadingLevel
    private let style: DSTextStyle
    private let uppercased: Bool

    /// - Parameters:
    ///   - style: aparência (`.title` para h1, `.headline` para h2, `.overline` para rótulo de seção).
    ///     Em `.overline` o texto aparece em maiúsculas, mas o leitor ouve o texto normal.
    public init(_ title: String, level: HeadingLevel, style: DSTextStyle? = nil) {
        self.title = title
        self.level = level
        let resolved = style ?? Self.defaultStyle(for: level)
        self.style = resolved
        uppercased = resolved == .overline
    }

    public var body: some View {
        Text(verbatim: uppercased ? title.uppercased(with: .ptBR) : title)
            .dsFont(style)
            .foregroundStyle(Color.ds(uppercased ? DSColor.textMuted : DSColor.textInk))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(verbatim: title))
            .heading(level)
    }

    static func defaultStyle(for level: HeadingLevel) -> DSTextStyle {
        switch level {
        case .h1: .title
        case .h2: .headline
        case .h3: .cardTitle
        }
    }
}

/// Cabeçalho só para o leitor de tela (visualmente oculto): a seção não tem título visível no protótipo,
/// mas continua no rotor de títulos (a11y-nativo §2). Mesmo nome do Android (`VisuallyHiddenHeading`).
/// Ocupa 1×1 pt, sem cor; o nome vem do `title`.
public struct VisuallyHiddenHeading: View {
    private let title: String
    private let level: HeadingLevel

    public init(_ title: String, level: HeadingLevel = .h2) {
        self.title = title
        self.level = level
    }

    public var body: some View {
        Text(verbatim: title)
            .font(.caption2)
            .foregroundStyle(.clear)
            .lineLimit(1)
            .frame(width: 1, height: 1, alignment: .topLeading)
            .clipped()
            .accessibilityLabel(Text(verbatim: title))
            .heading(level)
            .allowsHitTesting(false)
    }
}

extension View {
    /// Põe um `VisuallyHiddenHeading` antes deste conteúdo, sem ocupar espaço no layout.
    public func visuallyHiddenHeading(_ title: String, level: HeadingLevel = .h2) -> some View {
        ZStack(alignment: .topLeading) {
            VisuallyHiddenHeading(title, level: level)
            self
        }
    }
}

#Preview("Cabeçalhos") {
    VStack(spacing: DSSpace.md) {
        SectionHeader("Ana Ribeiro", level: .h1)
        SectionHeader("Resumo do mandato em 2027", level: .h2)
        SectionHeader("Resumo do mandato em 2027", level: .h2, style: .overline)
        SectionHeader("Quer UBS abertas até as 22h", level: .h3)
    }
    .padding()
    .background(Color.ds(DSColor.bgCanvas))
}
