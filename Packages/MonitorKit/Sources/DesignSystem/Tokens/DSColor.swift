import SwiftUI
import UIKit

/// Token de cor com os dois temas (contracts/design/tokens.json, direção Híbrido).
/// O contraste foi medido no contrato contra `bg/surface` do mesmo tema (texto ≥ 4,5:1).
public struct ColorToken: Sendable, Hashable {
    /// Nome no `tokens.json` (ex.: `text/ink`).
    public let name: String
    /// RGB `0xRRGGBB` no tema claro.
    public let light: UInt32
    /// RGB `0xRRGGBB` no tema escuro.
    public let dark: UInt32
    /// Variante do tema claro com "Aumentar contraste" ligado (`nil` = usa `light`).
    public let lightHighContrast: UInt32?
    /// Variante do tema escuro com "Aumentar contraste" ligado (`nil` = usa `dark`).
    public let darkHighContrast: UInt32?

    public init(_ name: String, light: UInt32, dark: UInt32, lightHighContrast: UInt32? = nil, darkHighContrast: UInt32? = nil) {
        self.name = name
        self.light = light
        self.dark = dark
        self.lightHighContrast = lightHighContrast
        self.darkHighContrast = darkHighContrast
    }

    /// RGB do token para o tema e o nível de contraste pedidos (a11y-nativo §14).
    public func rgb(dark isDark: Bool, highContrast: Bool) -> UInt32 {
        switch (isDark, highContrast) {
        case (false, false): light
        case (true, false): dark
        case (false, true): lightHighContrast ?? light
        case (true, true): darkHighContrast ?? dark
        }
    }

    /// Cor dinâmica: troca sozinha com o tema do sistema.
    public var color: Color { Color(uiColor: uiColor) }

    /// Resolve tema (`userInterfaceStyle`) e "Aumentar contraste" (`accessibilityContrast`).
    public var uiColor: UIColor {
        let token = self
        return UIColor { traits in
            UIColor(rgb: token.rgb(dark: traits.userInterfaceStyle == .dark, highContrast: traits.accessibilityContrast == .high))
        }
    }
}

/// Paleta do app. Use `DSColor.textInk.color` (ou `Color.ds(.textInk)`), nunca hex solto.
public enum DSColor {
    public static let bgCanvas = ColorToken("bg/canvas", light: 0xF1F1EE, dark: 0x0F1012)
    public static let bgSurface = ColorToken("bg/surface", light: 0xFFFFFF, dark: 0x1A1C1F)
    public static let lineBorder = ColorToken("line/border", light: 0xE2E2DD, dark: 0x2C2F33, lightHighContrast: 0x767B84, darkHighContrast: 0x8A8F98)
    public static let textInk = ColorToken("text/ink", light: 0x15171A, dark: 0xF1F1EE)
    public static let textBody = ColorToken("text/body", light: 0x3A3D42, dark: 0xC9CCD1)
    public static let textMuted = ColorToken("text/muted", light: 0x5B5F66, dark: 0x9A9FA7, lightHighContrast: 0x3A3D42, darkHighContrast: 0xC9CCD1)
    public static let accent = ColorToken("accent", light: 0x1F47C2, dark: 0x7B9BFF)
    public static let accentOn = ColorToken("accent/on", light: 0xFFFFFF, dark: 0x0F1012)
    public static let signalNao = ColorToken("signal/nao", light: 0xC2410C, dark: 0xFB8C5A)
    public static let signalGasto = ColorToken("signal/gasto", light: 0x9A3412, dark: 0xFDBA8C)
    public static let signalGastoBg = ColorToken("signal/gasto-bg", light: 0xFDF0E7, dark: 0x3A2416)
    /// Só para barras e marcadores decorativos, **nunca texto** (3,25:1 sobre `bg/surface` no claro).
    public static let graphNeutral = ColorToken("graph/neutral", light: 0x8A8F98, dark: 0x6B7079, lightHighContrast: 0x5B5F66, darkHighContrast: 0x9A9FA7)
    public static let dataBg = ColorToken("data/bg", light: 0x0D1117, dark: 0x0D1117)
    public static let dataInk = ColorToken("data/ink", light: 0xE6EDF3, dark: 0xE6EDF3)
    public static let dataMuted = ColorToken("data/muted", light: 0x9DA7B3, dark: 0x9DA7B3)
    public static let dataLine = ColorToken("data/line", light: 0x21262D, dark: 0x21262D)
    public static let dataLime = ColorToken("data/lime", light: 0xB8F35A, dark: 0xB8F35A)
    public static let dataOff = ColorToken("data/off", light: 0x6E7681, dark: 0x6E7681)
    public static let segmentTrack = ColorToken("segment/track", light: 0xE6E6E1, dark: 0x2C2F33)

    // Avatar de iniciais. Fora do `tokens.json` (vem do protótipo Hibrido-Perfil: fundo #E3E8F6, iniciais
    // #1A3A8F); o escuro foi derivado para não repetir o `accent` da capa. Não entram em `all`.
    public static let avatarBg = ColorToken("avatar/bg", light: 0xE3E8F6, dark: 0x22305A)
    public static let avatarInk = ColorToken("avatar/ink", light: 0x1A3A8F, dark: 0xD6E0FF)

    // Card escuro "Mito ou verdade?" do Entenda. O contrato 04 cita `bg/inverse` (#15171A), que ainda não está no
    // `tokens.json`; os textos vêm do protótipo Hibrido-Entenda (#FFFFFF, #E4E5E7, #C9CCD1). No escuro o card sobe um
    // degrau (#2C2F33, o `segment/track` escuro) para não sumir no `bg/canvas`, com borda. Não entram em `all`;
    // o contraste (≥ 4,5:1 nos dois temas) é medido em `TokensTests`.
    public static let inverseBg = ColorToken("bg/inverse", light: 0x15171A, dark: 0x2C2F33)
    public static let inverseInk = ColorToken("inverse/ink", light: 0xFFFFFF, dark: 0xF1F1EE)
    public static let inverseBody = ColorToken("inverse/body", light: 0xE4E5E7, dark: 0xE4E5E7)
    public static let inverseMuted = ColorToken("inverse/muted", light: 0xC9CCD1, dark: 0xC9CCD1)
    /// Borda do card escuro: invisível no claro (mesma cor do card), `graph/neutral` escuro no escuro.
    public static let inverseBorda = ColorToken("inverse/border", light: 0x15171A, dark: 0x4A4E55)

    /// Todos os tokens (o teste confere com o `tokens.json` do contrato).
    public static let all: [ColorToken] = [
        bgCanvas, bgSurface, lineBorder, textInk, textBody, textMuted, accent, accentOn,
        signalNao, signalGasto, signalGastoBg, graphNeutral, dataBg, dataInk, dataMuted,
        dataLine, dataLime, dataOff, segmentTrack,
    ]
}

extension Color {
    /// Cor do design system: `.foregroundStyle(Color.ds(DSColor.textInk))`.
    public static func ds(_ token: ColorToken) -> Color { token.color }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
