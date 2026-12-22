import SwiftUI

// Peças do card escuro "Em números" (data/bg, fonte mono). As cores data/* são iguais nos dois temas.

/// Grade de presença (quadradinhos: preenchido lima = presente, só contorno = ausente; forma além da cor).
/// **Um** elemento com papel de imagem e resumo em texto (a11y-nativo §7):
/// "Presente em 18 dos últimos 20 dias com sessão; ausente no 6º e no 15º".
/// O cabeçalho opcional ("PRESENÇA · ÚLTIMOS 20 DIAS COM SESSÃO" + "18/20") é visual e fica dentro do mesmo elemento.
public struct PresenceGrid: View {
    private let presencas: [Bool]
    private let titulo: String?
    private let columns: Int

    /// - Parameters:
    ///   - presencas: do dia com sessão mais antigo para o mais recente.
    ///   - titulo: overline visual ("Presença · últimos 20 dias com sessão"); `nil` = sem cabeçalho.
    public init(_ presencas: [Bool], titulo: String? = nil, columns: Int = 10) {
        self.presencas = presencas
        self.titulo = titulo
        self.columns = columns
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let titulo {
                AdaptiveStack(spacing: DSSpace.sm, verticalAlignment: .firstTextBaseline) {
                    Text(verbatim: titulo.uppercased(with: .ptBR))
                        .dsFont(.dataOverline)
                        .foregroundStyle(Color.ds(DSColor.dataMuted))
                    Spacer(minLength: 0)
                    Text(verbatim: FormatoPresenca.fracao(presencas))
                        .dsFont(.data)
                        .foregroundStyle(Color.ds(DSColor.dataInk))
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: max(columns, 1)), spacing: 5) {
                ForEach(Array(presencas.enumerated()), id: \.offset) { _, presente in
                    PresenceCell(presente: presente)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: FormatoPresenca.resumo(presencas)))
        .accessibilityAddTraits(.isImage)
    }
}

private struct PresenceCell: View {
    let presente: Bool
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(presente ? Color.ds(DSColor.dataLime) : .clear)
            .overlay {
                if !presente {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.ds(DSColor.dataOff), lineWidth: 1.5)
                }
            }
            .frame(height: height)
    }
}

/// Linha chave/valor mono do card de dados (`cota_2027  R$ 112.340,18`).
/// **Um** elemento com label humano (a11y-nativo §7): a chave técnica nunca é lida.
public struct DataRow: View {
    private let key: String
    private let value: String
    private let accessibilityLabel: String
    private let showDivider: Bool

    /// - Parameters:
    ///   - accessibilityLabel: frase humana ("Cota parlamentar em 2027: 112 mil reais"). Obrigatória.
    ///   - showDivider: filete acima da linha; `false` na primeira linha de um card sem nada em cima.
    public init(key: String, value: String, accessibilityLabel: String, showDivider: Bool = true) {
        self.showDivider = showDivider
        self.key = key
        self.value = value
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showDivider {
                Rectangle()
                    .fill(Color.ds(DSColor.dataLine))
                    .frame(height: 1)
                    .padding(.bottom, DSSpace.sm)
            }
            AdaptiveStack(spacing: DSSpace.md, verticalAlignment: .firstTextBaseline) {
                Text(verbatim: key)
                    .foregroundStyle(Color.ds(DSColor.dataMuted))
                Spacer(minLength: 0)
                Text(verbatim: value)
                    .foregroundStyle(Color.ds(DSColor.dataInk))
            }
            .dsFont(.data)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }
}

/// Rodapé de fontes do card "Em números" ("fontes: câmara · tse · portal da transparência"),
/// em mono 11 `data/muted`. Com `accessibilityLabel`, o leitor de tela fala a versão sem pontos médios
/// ("Fontes: câmara dos deputados, tse, portal da transparência").
public struct DataCardFooter: View {
    private let text: String
    private let accessibilityLabel: String?

    public init(_ text: String, accessibilityLabel: String? = nil) {
        self.text = text
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        Text(verbatim: text)
            .dsFont(.dataOverline)
            .foregroundStyle(Color.ds(DSColor.dataMuted))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(verbatim: accessibilityLabel ?? text))
    }
}

/// Fundo do card "Em números" (`data/bg`, raio 16) com borda `data/line`: no tema escuro o `data/bg` fica
/// quase igual ao `bg/canvas` (1,01:1) e a borda é o que mostra o limite do card.
public struct DataCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) { content }
            .padding(DSSpace.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.ds(DSColor.dataBg), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.dataLine))
            }
    }
}

#Preview("Em números") {
    let presencas = (1...20).map { $0 != 6 && $0 != 15 }
    return ScrollView {
        DataCard {
            PresenceGrid(presencas, titulo: "Presença · últimos 20 dias com sessão")
            DataRow(key: "cota_2027", value: FormatoDinheiro.completo(centavos: 11_234_018),
                    accessibilityLabel: "Cota parlamentar em 2027: \(FormatoDinheiro.porExtenso(centavos: 11_234_018))")
            DataRow(key: "votou_com_partido", value: "94%", accessibilityLabel: "Votou com o partido em 94% das votações")
            DataCardFooter("fontes: câmara · tse · portal da transparência")
        }
        .padding()
    }
    .background(Color.ds(DSColor.bgCanvas))
}

#Preview("Em números — AX5") {
    let presencas = (1...20).map { $0 != 6 && $0 != 15 }
    return ScrollView {
        DataCard {
            PresenceGrid(presencas, titulo: "Presença · últimos 20 dias com sessão")
            DataRow(key: "patrimonio_tse_2026", value: FormatoDinheiro.completo(centavos: 124_000_000),
                    accessibilityLabel: "Patrimônio declarado ao TSE em 2026: 1,2 milhão de reais")
        }
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility5)
    .preferredColorScheme(.dark)
}
