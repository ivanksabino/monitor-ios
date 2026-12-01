import CoreText
@testable import DesignSystem
import Foundation
import Testing
import TestSupport
import UIKit

@Suite("Tokens do Híbrido e fontes embarcadas")
struct TokensTests {
    // MARK: - Cores

    @Test("Toda cor do tokens.json existe no DS com os mesmos hex nos dois temas")
    func coresBatemComOContrato() throws {
        let tokens = try Self.contractTokens()
        let colors = try #require(tokens["color"] as? [String: [String: Any]])
        let porNome = Dictionary(uniqueKeysWithValues: DSColor.all.map { ($0.name, $0) })

        #expect(Set(colors.keys) == Set(porNome.keys))
        for (nome, valores) in colors {
            let token = try #require(porNome[nome], "token \(nome) ausente no DS")
            #expect(Self.hex(token.light) == (valores["light"] as? String)?.uppercased(), "claro de \(nome)")
            #expect(Self.hex(token.dark) == (valores["dark"] as? String)?.uppercased(), "escuro de \(nome)")
        }
    }

    @Test("A cor dinâmica resolve o hex certo em cada tema")
    func corDinamica() {
        let ink = DSColor.textInk.uiColor
        let light = ink.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let dark = ink.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        #expect(Self.rgb(light) == 0x15171A)
        #expect(Self.rgb(dark) == 0xF1F1EE)
    }

    @Test("Aumentar contraste resolve a variante; sem variante cai no hex normal")
    func altoContraste() {
        let muted = DSColor.textMuted.uiColor
        let hcLight = muted.resolvedColor(with: UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .light), UITraitCollection(accessibilityContrast: .high),
        ]))
        let hcDark = muted.resolvedColor(with: UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .dark), UITraitCollection(accessibilityContrast: .high),
        ]))
        #expect(Self.rgb(hcLight) == 0x3A3D42)
        #expect(Self.rgb(hcDark) == 0xC9CCD1)
        let inkHC = DSColor.textInk.uiColor.resolvedColor(with: UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .dark), UITraitCollection(accessibilityContrast: .high),
        ]))
        #expect(Self.rgb(inkHC) == 0xF1F1EE)
    }

    /// Pares texto/fundo que os componentes do DS usam de verdade (WCAG 1.4.3: 4,5:1 para texto comum).
    static let paresDeTexto: [(texto: ColorToken, fundo: ColorToken, onde: String)] = [
        (DSColor.textInk, DSColor.bgSurface, "título e texto principal"),
        (DSColor.textBody, DSColor.bgSurface, "corpo do post"),
        (DSColor.textMuted, DSColor.bgSurface, "data, legendas e fonte do post"),
        (DSColor.accent, DSColor.bgSurface, "link Ver explicação"),
        (DSColor.signalGasto, DSColor.bgSurface, "valor em destaque"),
        (PlacarItem.corDoNumero, DSColor.bgSurface, "número do placar"),
        (PlacarItem.corDoTitulo, DSColor.bgSurface, "legenda do placar"),
        (ChipTone.neutral.foreground, ChipTone.neutral.background, "chip neutro"),
        (ChipTone.accent.foreground, ChipTone.accent.background, "chip accent"),
        (ChipTone.gasto.foreground, ChipTone.gasto.background, "chip gasto"),
        (DSColor.accentOn, DSColor.accent, "botão primário"),
        (DSColor.textInk, DSColor.bgCanvas, "botão secundário"),
        (DSColor.textInk, DSColor.bgSurface, "segmento selecionado"),
        (DSColor.textMuted, DSColor.segmentTrack, "segmento não selecionado"),
        (DSColor.bgSurface, DSColor.textInk, "aba de seção selecionada"),
        (DSColor.textBody, DSColor.bgCanvas, "aba de seção não selecionada"),
        (DSColor.dataInk, DSColor.dataBg, "valor do card Em números"),
        (DSColor.dataMuted, DSColor.dataBg, "chave, overline e rodapé do card Em números"),
        (DSColor.avatarInk, DSColor.avatarBg, "iniciais do avatar"),
        (DSColor.dataInk, DSColor.bgInverse, "pergunta e resposta do card Mito ou verdade"),
        (DSColor.dataMuted, DSColor.bgInverse, "overline do card Mito ou verdade"),
        (DSColor.textWarning, DSColor.bgSurface, "rótulo Não faz do card do Entenda"),
        (DSColor.accent, DSColor.bgCanvas, "rótulo Você pode na caixa do card do Entenda"),
        (DSColor.textBody, DSColor.bgCanvas, "texto dos blocos na caixa do card do Entenda"),
    ]

    @Test("Avatar se distingue da capa accent nos dois temas (não repete a cor da capa)")
    func avatarDiferenteDaCapa() {
        for dark in [false, true] {
            let razao = Self.contrast(DSColor.avatarBg.rgb(dark: dark, highContrast: false), DSColor.accent.rgb(dark: dark, highContrast: false))
            #expect(razao >= 3, "avatar sobre a capa, \(dark ? "escuro" : "claro"): \(razao)")
        }
        #expect(!DSColor.all.contains(DSColor.avatarBg))
    }

    @Test("D-34: text/warning e bg/inverse no tokens.json; o card escuro do mito se destaca do fundo nos dois temas")
    func cardDoMito() {
        #expect(DSColor.all.contains(DSColor.bgInverse))
        #expect(DSColor.all.contains(DSColor.textWarning))
        // text/warning = signal/gasto (D-34).
        #expect(DSColor.textWarning.light == DSColor.signalGasto.light && DSColor.textWarning.dark == DSColor.signalGasto.dark)
        // No claro o card escuro contrasta forte com o fundo claro; no escuro ele sobe um degrau (com borda).
        #expect(Self.contrast(DSColor.bgInverse.light, DSColor.bgCanvas.light) >= 3)
        #expect(DSColor.bgInverse.dark != DSColor.bgCanvas.dark)
        // Borda do escuro em graph/neutral: visível contra o card e contra o fundo (a line/border escura some no card).
        #expect(Self.contrast(DSColor.graphNeutral.dark, DSColor.bgInverse.dark) >= 2)
        #expect(Self.contrast(DSColor.graphNeutral.dark, DSColor.bgCanvas.dark) >= 3)
    }

    @Test("Todo par texto/fundo dos componentes passa 4,5:1 nos dois temas, com e sem Aumentar contraste")
    func contrasteDosPares() {
        for par in Self.paresDeTexto {
            for dark in [false, true] {
                for high in [false, true] {
                    let razao = Self.contrast(par.texto.rgb(dark: dark, highContrast: high), par.fundo.rgb(dark: dark, highContrast: high))
                    #expect(razao >= 4.5, "\(par.onde) (\(par.texto.name) sobre \(par.fundo.name), \(dark ? "escuro" : "claro")\(high ? ", alto contraste" : "")): \(razao)")
                }
            }
        }
    }

    @Test("graph/neutral não serve para texto (por isso fica só em barra e marcador)")
    func graphNeutralNaoETexto() {
        #expect(Self.contrast(DSColor.graphNeutral.light, DSColor.bgSurface.light) < 4.5)
        #expect(!Self.paresDeTexto.contains { $0.texto == DSColor.graphNeutral })
    }

    // MARK: - Tipografia

    @Test("Tamanhos e alturas de linha batem com o tokens.json")
    func tipografiaBateComOContrato() throws {
        let tokens = try Self.contractTokens()
        let type = try #require(tokens["type"] as? [String: [String: Any]])
        let mapa: [String: DSTextStyle] = [
            "display": .display, "title": .title, "headline": .headline, "card-title": .cardTitle, "stat": .stat,
            "body": .body, "label": .label, "caption": .caption, "overline": .overline, "data": .data,
        ]
        #expect(Set(type.keys) == Set(mapa.keys))
        for (nome, valores) in type {
            let spec = try #require(mapa[nome]).spec
            #expect(Double(spec.size) == valores["size"] as? Double, "tamanho de \(nome)")
            #expect(abs(Double(spec.lineHeight) - ((valores["lineHeight"] as? Double) ?? 0)) < 0.001, "entrelinha de \(nome)")
            #expect(abs(Double(spec.tracking) - ((valores["tracking"] as? Double) ?? 0)) < 0.001, "tracking de \(nome)")
        }
    }

    // MARK: - Fontes

    @Test("As fontes do pacote registram e todos os nomes usados resolvem")
    func fontesRegistradas() {
        DSFonts.registerIfNeeded()
        #expect(DSFonts.registeredFiles.count == 5)
        for name in DSFonts.Name.all {
            #expect(UIFont(name: name, size: 17) != nil, "fonte \(name) não resolve")
        }
        for style in DSTextStyle.allCases {
            #expect(UIFont(name: style.spec.fontName, size: style.spec.size) != nil, "fonte de \(style) não resolve")
        }
    }

    @Test("Instâncias nomeadas das fontes variáveis aplicam o peso certo", arguments: [
        (DSFonts.Name.serifBold, 700.0),
        (DSFonts.Name.sansBold, 700.0),
        (DSFonts.Name.sansSemiBold, 600.0),
        (DSFonts.Name.sansRegular, 400.0),
    ])
    func pesoDaFonteVariavel(name: String, peso: Double) throws {
        DSFonts.registerIfNeeded()
        let font = try #require(UIFont(name: name, size: 17))
        let wght = NSNumber(value: 0x7767_6874)   // 'wght'
        let variation = CTFontCopyVariation(font as CTFont) as? [NSNumber: NSNumber] ?? [:]
        // A instância padrão da fonte variável não traz dicionário de variação: vale o padrão do eixo.
        let axes = CTFontCopyVariationAxes(font as CTFont) as? [[String: Any]] ?? []
        let axisDefault = axes
            .first { ($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber) == wght }?[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber
        #expect((variation[wght] ?? axisDefault)?.doubleValue == peso)
    }

    // MARK: - Apoio

    static func contractTokens() throws -> [String: Any] {
        let url = ContractFixtures.directory.deletingLastPathComponent().appending(path: "design/tokens.json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try #require(object as? [String: Any])
    }

    /// Razão de contraste WCAG 2.x entre dois RGB.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let c = Double((rgb >> shift) & 0xFF) / 255
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func hex(_ rgb: UInt32) -> String { String(format: "#%06X", rgb) }

    static func rgb(_ color: UIColor) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (UInt32((r * 255).rounded()) << 16) | (UInt32((g * 255).rounded()) << 8) | UInt32((b * 255).rounded())
    }
}
