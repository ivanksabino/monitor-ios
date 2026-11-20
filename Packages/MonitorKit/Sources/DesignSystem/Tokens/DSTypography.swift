import SwiftUI

/// Estilos de texto do Híbrido (tokens.json `type`). Toda fonte escala com Dynamic Type:
/// `Font.custom(_:size:relativeTo:)` acompanha o estilo de sistema equivalente até AX5 (a11y-nativo §13).
///
/// Uso: `Text("…").dsFont(.title)` (aplica fonte, entrelinha e tracking escalados).
public enum DSTextStyle: String, Sendable, CaseIterable {
    case display
    case title
    case headline
    case cardTitle
    case stat
    case body
    case label
    case caption
    case overline
    case data
    /// Texto de chip (Inter 12/600). Não está no `tokens.json`; vem das pranchas.
    case chip
    /// Chip de tipo no card de post (Inter 12/700). Vem do protótipo Hibrido-Perfil.
    case chipBold
    /// Segmento do controle segmentado (Inter 14/700). Vem do protótipo Hibrido-Perfil.
    case tab
    /// Chip de aba de seção (Inter 14/600). Vem do protótipo Hibrido-Perfil.
    case sectionTab
    /// Overline e rodapé do card escuro "Em números" (IBM Plex Mono 11/500, tracking 0,08 em).
    case dataOverline

    public struct Spec: Sendable, Equatable {
        public let fontName: String
        public let size: CGFloat
        public let relativeTo: Font.TextStyle
        /// Altura de linha como múltiplo do tamanho (tokens.json `lineHeight`).
        public let lineHeight: CGFloat
        /// Tracking em `em` (tokens.json `tracking`).
        public let tracking: CGFloat
    }

    public var spec: Spec {
        switch self {
        case .display: Spec(fontName: DSFonts.Name.serifBold, size: 34, relativeTo: .largeTitle, lineHeight: 1.05, tracking: -0.01)
        case .title: Spec(fontName: DSFonts.Name.serifBold, size: 30, relativeTo: .title, lineHeight: 1.05, tracking: -0.01)
        case .headline: Spec(fontName: DSFonts.Name.serifBold, size: 22, relativeTo: .title2, lineHeight: 1.15, tracking: 0)
        case .cardTitle: Spec(fontName: DSFonts.Name.serifBold, size: 21, relativeTo: .title3, lineHeight: 1.15, tracking: 0)
        case .stat: Spec(fontName: DSFonts.Name.serifBold, size: 28, relativeTo: .title, lineHeight: 1.1, tracking: 0)
        case .body: Spec(fontName: DSFonts.Name.sansRegular, size: 17, relativeTo: .body, lineHeight: 1.45, tracking: 0)
        case .label: Spec(fontName: DSFonts.Name.sansBold, size: 15, relativeTo: .subheadline, lineHeight: 1.2, tracking: 0)
        case .caption: Spec(fontName: DSFonts.Name.sansRegular, size: 13, relativeTo: .footnote, lineHeight: 1.3, tracking: 0)
        case .overline: Spec(fontName: DSFonts.Name.sansBold, size: 12, relativeTo: .caption2, lineHeight: 1.2, tracking: 0.08)
        case .data: Spec(fontName: DSFonts.Name.monoMedium, size: 13, relativeTo: .footnote, lineHeight: 1.3, tracking: 0)
        case .chip: Spec(fontName: DSFonts.Name.sansSemiBold, size: 12, relativeTo: .caption, lineHeight: 1.2, tracking: 0)
        case .chipBold: Spec(fontName: DSFonts.Name.sansBold, size: 12, relativeTo: .caption, lineHeight: 1.2, tracking: 0)
        case .tab: Spec(fontName: DSFonts.Name.sansBold, size: 14, relativeTo: .subheadline, lineHeight: 1.2, tracking: 0)
        case .sectionTab: Spec(fontName: DSFonts.Name.sansSemiBold, size: 14, relativeTo: .subheadline, lineHeight: 1.2, tracking: 0)
        case .dataOverline: Spec(fontName: DSFonts.Name.monoMedium, size: 11, relativeTo: .caption2, lineHeight: 1.3, tracking: 0.08)
        }
    }

    /// Fonte que escala com Dynamic Type.
    public var font: Font {
        DSFonts.registerIfNeeded()
        return Font.custom(spec.fontName, size: spec.size, relativeTo: spec.relativeTo)
    }

    /// Espaço extra entre linhas (antes do Dynamic Type), descontando a entrelinha natural (~1,2) da fonte.
    var baseLineSpacing: CGFloat { max(0, spec.size * (spec.lineHeight - 1.2)) }

    /// Tracking em pontos (antes do Dynamic Type).
    var baseTracking: CGFloat { spec.size * spec.tracking }
}

extension View {
    /// Aplica um estilo de texto do DS (fonte, entrelinha e tracking, todos escalando com Dynamic Type).
    public func dsFont(_ style: DSTextStyle) -> some View {
        modifier(DSFontModifier(style: style))
    }
}

private struct DSFontModifier: ViewModifier {
    let style: DSTextStyle
    @ScaledMetric private var lineSpacing: CGFloat
    @ScaledMetric private var tracking: CGFloat

    init(style: DSTextStyle) {
        self.style = style
        _lineSpacing = ScaledMetric(wrappedValue: style.baseLineSpacing, relativeTo: style.spec.relativeTo)
        _tracking = ScaledMetric(wrappedValue: style.baseTracking, relativeTo: style.spec.relativeTo)
    }

    func body(content: Content) -> some View {
        content
            .font(style.font)
            .lineSpacing(lineSpacing)
            .tracking(tracking)
    }
}
