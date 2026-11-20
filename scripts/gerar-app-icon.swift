#!/usr/bin/env swift
// Gera o AppIcon provisório (monograma "MC") em App/Resources/Assets.xcassets/AppIcon.appiconset.
// Cores de contracts/design/tokens.json: claro = "MC" branco (accent/on) sobre accent claro;
// escuro = "MC" accent escuro sobre bg/canvas escuro; tinted = "MC" branco sobre preto (o sistema tinge).
//
// Uso (a partir de ios/): swift scripts/gerar-app-icon.swift
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let lado = 1024
let raiz = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let destino = raiz.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")
let fonteURL = raiz.appendingPathComponent("Packages/MonitorKit/Sources/DesignSystem/Resources/Fonts/IBMPlexMono-SemiBold.ttf")

func cor(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

func fonte(tamanho: CGFloat) -> CTFont {
    guard let descritores = CTFontManagerCreateFontDescriptorsFromURL(fonteURL as CFURL) as? [CTFontDescriptor],
          let descritor = descritores.first else {
        fatalError("fonte não encontrada em \(fonteURL.path)")
    }
    return CTFontCreateWithFontDescriptor(descritor, tamanho, nil)
}

func gerar(arquivo: String, fundo: CGColor, texto: CGColor) throws {
    let espaco = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: 0,
        space: espaco, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { fatalError("sem contexto") }
    ctx.setFillColor(fundo)
    ctx.fill(CGRect(x: 0, y: 0, width: lado, height: lado))

    let atributos: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): fonte(tamanho: 440),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): texto,
        NSAttributedString.Key(kCTKernAttributeName as String): -24,
    ]
    let linha = CTLineCreateWithAttributedString(NSAttributedString(string: "MC", attributes: atributos))
    let caixa = CTLineGetImageBounds(linha, ctx)
    ctx.textPosition = CGPoint(
        x: (CGFloat(lado) - caixa.width) / 2 - caixa.minX,
        y: (CGFloat(lado) - caixa.height) / 2 - caixa.minY
    )
    CTLineDraw(linha, ctx)

    guard let imagem = ctx.makeImage(),
          let saida = CGImageDestinationCreateWithURL(
              destino.appendingPathComponent(arquivo) as CFURL, UTType.png.identifier as CFString, 1, nil
          ) else { fatalError("falha ao gravar \(arquivo)") }
    CGImageDestinationAddImage(saida, imagem, nil)
    guard CGImageDestinationFinalize(saida) else { fatalError("falha ao gravar \(arquivo)") }
    print("gerado \(arquivo)")
}

try gerar(arquivo: "AppIcon.png", fundo: cor(0x1F47C2), texto: cor(0xFFFFFF))
try gerar(arquivo: "AppIcon-Dark.png", fundo: cor(0x0F1012), texto: cor(0x7B9BFF))
try gerar(arquivo: "AppIcon-Tinted.png", fundo: cor(0x000000), texto: cor(0xFFFFFF))

let contents = """
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon-Dark.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon-Tinted.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

"""
try contents.write(to: destino.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
