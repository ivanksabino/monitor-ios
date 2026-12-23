import SwiftUI

// Componentes da seção Dinheiro do Perfil (`telas/02-dinheiro.md`), com o mesmo nome no Android:
// `MonthBarChart`, `ValueRow`, `ProportionBar`, `ValueTile`, `NoteCard`, `ExternalLinkRow`.
// O DS não conhece o Domain: a feature entrega textos prontos (visual e falado) e proporções.

// MARK: - ProportionBar

/// Barra de proporção horizontal (trilho + preenchimento).
///
/// - **Decorativa** (`accessibilityLabel == nil`): fora da árvore (barra de categoria; o percentual está no
///   label da linha).
/// - **Informativa** (com label): um elemento **imagem** ("37% do valor empenhado em emendas já foi pago").
/// Cor nunca sozinha: o percentual também está no texto ao lado.
public struct ProportionBar: View {
    public enum Fill: Sendable {
        /// `accent` (o destaque: maior categoria, valor pago).
        case accent
        /// `graph/neutral` (as demais categorias).
        case neutral
    }

    public enum Track: Sendable {
        /// `bg/canvas` (barras de categoria sobre `bg/surface`).
        case canvas
        /// `segment/track` (progresso das emendas).
        case segment
    }

    private let fraction: Double
    private let height: CGFloat
    private let fill: Fill
    private let track: Track
    private let accessibilityLabel: String?

    /// - Parameter fraction: 0...1 (valores fora são limitados).
    public init(fraction: Double, height: CGFloat = 8, fill: Fill = .accent, track: Track = .canvas, accessibilityLabel: String? = nil) {
        self.fraction = fraction
        self.height = height
        self.fill = fill
        self.track = track
        self.accessibilityLabel = accessibilityLabel
    }

    /// Fração usada no desenho (0...1; `NaN` vira 0).
    public static func clamped(_ fraction: Double) -> Double {
        fraction.isNaN ? 0 : min(max(fraction, 0), 1)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        let bar = GeometryReader { proxy in
            ZStack(alignment: .leading) {
                shape.fill(Color.ds(track == .canvas ? DSColor.bgCanvas : DSColor.segmentTrack))
                shape
                    .fill(Color.ds(fill == .accent ? DSColor.accent : DSColor.graphNeutral))
                    .frame(width: proxy.size.width * Self.clamped(fraction))
            }
        }
        .frame(height: height)

        if let accessibilityLabel {
            bar
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: accessibilityLabel))
                .accessibilityAddTraits(.isImage)
        } else {
            bar.accessibilityHidden(true)
        }
    }
}

// MARK: - ValueRow

/// Linha nome → valor (categoria, fornecedor, destino). **Uma parada por linha**, na ordem
/// rótulo → descrição → valor (a11y-nativo §9): "Passagens aéreas, 48,1 mil reais, 43% da cota".
/// A barra de proporção dentro dela é decorativa. Em tamanho de acessibilidade (ou quando não cabe), o valor
/// desce para baixo do nome.
public struct ValueRow: View {
    /// Barra de proporção decorativa abaixo da linha.
    public struct Proportion: Sendable {
        public let fraction: Double
        public let fill: ProportionBar.Fill

        public init(fraction: Double, fill: ProportionBar.Fill) {
            self.fraction = fraction
            self.fill = fill
        }
    }

    private let title: String
    private let titleBold: Bool
    private let detail: String?
    private let secondDetail: String?
    private let value: String
    private let proportion: Proportion?
    private let showsDivider: Bool
    private let accessibilityLabel: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - title: nome visível ("Passagens aéreas", "João Pessoa · saúde").
    ///   - titleBold: nome em negrito (fornecedores).
    ///   - detail: linha de baixo em `text/muted` ("Passagens · 31 notas").
    ///   - secondDetail: mais uma linha, abaixo do `detail` e no mesmo estilo ("CPF 111.222.333-00").
    ///   - value: valor visual à direita, em negrito ("R$ 48,1 mil").
    ///   - accessibilityLabel: a frase da linha inteira, com o valor por extenso.
    public init(
        title: String,
        titleBold: Bool = false,
        detail: String? = nil,
        secondDetail: String? = nil,
        value: String,
        proportion: Proportion? = nil,
        showsDivider: Bool = false,
        accessibilityLabel: String
    ) {
        self.title = title
        self.titleBold = titleBold
        self.detail = detail
        self.secondDetail = secondDetail
        self.value = value
        self.proportion = proportion
        self.showsDivider = showsDivider
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            linha
            if let proportion {
                ProportionBar(fraction: proportion.fraction, height: 8, fill: proportion.fill, track: .canvas)
            }
        }
        .padding(.vertical, showsDivider ? DSSpace.md : 0)
        // Antes do filete: ele vai até a borda do card mesmo com texto curto empilhado (fonte grande).
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color.ds(DSColor.lineBorder))
                    .frame(height: 1)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }

    @ViewBuilder
    private var linha: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                nome
                valor
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: DSSpace.md) {
                    nome
                    Spacer(minLength: DSSpace.sm)
                    valor
                }
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    nome
                    valor
                }
            }
        }
    }

    private var nome: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .dsFont(titleBold ? .label : .body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
            ForEach([detail, secondDetail].compactMap(\.self), id: \.self) { texto in
                Text(verbatim: texto)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var valor: some View {
        Text(verbatim: value)
            .dsFont(.label)
            .foregroundStyle(Color.ds(DSColor.textInk))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - ValueTile

/// Bloco de valor com legenda (patrimônio por eleição): legenda `caption` + valor em serifa 22/700.
/// **Um** elemento, valor primeiro (D-22): "980 mil reais, declarado ao TSE na eleição de 2022".
/// Numa grade, use `AdaptiveGrid` (2 colunas → 1 em tamanho de acessibilidade).
public struct ValueTile: View {
    private let caption: String
    private let value: String
    private let accessibilityLabel: String

    public init(caption: String, value: String, accessibilityLabel: String) {
        self.caption = caption
        self.value = value
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            Text(verbatim: caption)
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
            Text(verbatim: value)
                .dsFont(.headline)
                .foregroundStyle(Color.ds(DSColor.textInk))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DSSpace.md)
        .background(Color.ds(DSColor.bgCanvas), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }
}

// MARK: - NoteCard

/// Card de nota explicativa ("Como ler"): fundo `data/bg`, texto `data/ink`, overline `data/muted` (fixos nos
/// dois temas), raio 16. **Um** elemento ("Como ler. Cota não é salário. …"); o overline **não** é cabeçalho.
public struct NoteCard: View {
    private let overline: String
    private let text: String

    /// - Parameter overline: texto normal ("Como ler"); aparece em maiúsculas, o leitor ouve o texto normal.
    public init(overline: String, text: String) {
        self.overline = overline
        self.text = text
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            Text(verbatim: overline.uppercased(with: .ptBR))
                .dsFont(.dataOverline)
                .foregroundStyle(Color.ds(DSColor.dataMuted))
            Text(verbatim: text)
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.dataInk))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DSSpace.lg)
        .background(Color.ds(DSColor.dataBg), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.accessibilityLabel(overline: overline, text: text)))
    }

    public static func accessibilityLabel(overline: String, text: String) -> String {
        L10n.tr("nota.label \(overline) \(text)")
    }
}

// MARK: - ExternalLinkRow

/// Link para fora do app ("Ver as 214 notas na Câmara"). Papel de **link**; nome com o texto visível primeiro e o
/// aviso no fim, "Ver as 214 notas na Câmara. Abre fora do app" (D-33, WCAG 2.5.3). Ícone de seta diagonal
/// decorativo. Altura mínima 44 pt.
public struct ExternalLinkRow: View {
    private let title: String
    private let action: () -> Void

    public init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                Text(verbatim: title)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "arrow.up.right")
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .dsFont(.label)
            .foregroundStyle(Color.ds(DSColor.accent))
            .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // D-33: "<texto>. Abre fora do app"; o texto visível sozinho também aciona pelo Controle por Voz.
        .accessibilityLabel(Text(verbatim: FormatoLinkExterno.nome(title)))
        .accessibilityInputLabels([Text(verbatim: title), Text(verbatim: FormatoLinkExterno.nome(title))])
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
    }
}

// MARK: - MonthBarChart

/// Um mês do `MonthBarChart`.
public struct MonthBarItem: Identifiable, Sendable, Equatable {
    /// Id estável do mês (`AAAA-MM`).
    public let id: String
    /// Sigla visual no eixo ("M"); fora da árvore.
    public let sigla: String
    /// Nome visível na lista de meses (tamanho de acessibilidade): "Março".
    public let nome: String
    /// Valor visível na lista de meses: "R$ 14,2 mil".
    public let valor: String
    /// Altura relativa ao maior mês (0...1).
    public let proporcao: Double
    /// "Março, 14,2 mil reais" (o estado selecionado vai na semântica, não no label).
    public let accessibilityLabel: String
    public let testID: String

    public init(id: String, sigla: String, nome: String, valor: String, proporcao: Double, accessibilityLabel: String, testID: String) {
        self.id = id
        self.sigla = sigla
        self.nome = nome
        self.valor = valor
        self.proporcao = proporcao
        self.accessibilityLabel = accessibilityLabel
        self.testID = testID
    }
}

/// Gráfico de barras mensal com seleção de mês. Acessibilidade em **dois níveis** (telas/02-dinheiro.md):
/// 1. um elemento **imagem** com o resumo, antes das barras (`summaryTestID`);
/// 2. as barras no **contrato de abas** (a11y-nativo §5): contêiner `.contain` + barra de abas com nome
///    ("Escolha um mês"), cada barra um botão `.isSelected` no selecionado, posição "3 de 10" nativa, troca
///    idempotente. Siglas fora da árvore.
///
/// Alvo: a coluna inteira (≈ 30 × 132 pt; exceção à regra de 44 pt aceita no D-27, passa no AA 24 × 24).
/// Em tamanho de acessibilidade o gráfico vira **lista de meses** (D-27), com os mesmos ids e semântica.
public struct MonthBarChart: View {
    private let items: [MonthBarItem]
    @Binding private var selection: String?
    private let summary: String
    private let summaryTestID: String
    private let groupLabel: String
    private let groupTestID: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Altura da área das barras (a maior barra tem `alturaMaximaBarra`).
    static let alturaGrafico: CGFloat = 132
    static let alturaMaximaBarra: CGFloat = 120
    static let espacoEntreBarras: CGFloat = 4
    static let raioDoTopo: CGFloat = 5

    public init(
        _ items: [MonthBarItem],
        selection: Binding<String?>,
        summary: String,
        summaryTestID: String,
        groupLabel: String,
        groupTestID: String
    ) {
        self.items = items
        _selection = selection
        self.summary = summary
        self.summaryTestID = summaryTestID
        self.groupLabel = groupLabel
        self.groupTestID = groupTestID
    }

    /// Lista de meses em vez de barras (D-27).
    public static func usaLista(_ size: DynamicTypeSize) -> Bool { size.isAccessibilitySize }

    public var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            resumo
            Group {
                if Self.usaLista(dynamicTypeSize) {
                    lista
                } else {
                    barras
                }
            }
            .modifier(TabGroupAccessibility(label: groupLabel))
            .accessibilityIdentifier(groupTestID)
        }
    }

    /// Resumo como imagem, antes das barras. Ocupa 1 pt de altura (o desenho já está nas barras).
    private var resumo: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 1)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: summary))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(summaryTestID)
    }

    private var barras: some View {
        HStack(alignment: .bottom, spacing: Self.espacoEntreBarras) {
            ForEach(items) { item in
                let selecionado = item.id == selection
                Button {
                    selecionar(item.id)
                } label: {
                    VStack(spacing: DSSpace.xs) {
                        ZStack(alignment: .bottom) {
                            Color.clear
                            UnevenRoundedRectangle(
                                topLeadingRadius: Self.raioDoTopo, topTrailingRadius: Self.raioDoTopo, style: .continuous
                            )
                            .fill(Color.ds(selecionado ? DSColor.accent : DSColor.graphNeutral))
                            .frame(height: max(2, Self.alturaMaximaBarra * ProportionBar.clamped(item.proporcao)))
                        }
                        .frame(height: Self.alturaGrafico)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(Color.ds(DSColor.lineBorder))
                                .frame(height: 1)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: item.sigla)
                            .font(DSTextStyle.caption.font)
                            .fontWeight(selecionado ? .heavy : .regular)
                            .foregroundStyle(Color.ds(selecionado ? DSColor.textInk : DSColor.textMuted))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: item.accessibilityLabel))
                .modifier(TabOptionAccessibility(isSelected: selecionado, testID: item.testID))
            }
        }
    }

    private var lista: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            ForEach(items) { item in
                let selecionado = item.id == selection
                Button {
                    selecionar(item.id)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                        // Forma além da cor (a11y-nativo §14): o selecionado tem o círculo preenchido.
                        Image(systemName: selecionado ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(Color.ds(selecionado ? DSColor.accent : DSColor.textMuted))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.nome)
                                .dsFont(selecionado ? .label : .body)
                            Text(verbatim: item.valor)
                                .dsFont(.label)
                        }
                        .foregroundStyle(Color.ds(DSColor.textInk))
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, DSSpace.xs)
                    .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: item.accessibilityLabel))
                .modifier(TabOptionAccessibility(isSelected: selecionado, testID: item.testID))
            }
        }
    }

    private func selecionar(_ id: String) {
        if let atual = selection, TabSelection.change(from: atual, to: id) == nil { return }
        selection = id
    }
}

#Preview("Dinheiro — componentes") {
    struct Demo: View {
        @State var mes: String? = "2027-10"
        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.lg) {
                    MonthBarChart(
                        (1...10).map { mes in
                            MonthBarItem(
                                id: String(format: "2027-%02d", mes), sigla: FormatoData.siglaDoMes(mes),
                                nome: FormatoData.nomeDoMesInicial(mes), valor: "R$ 12,7 mil",
                                proporcao: Double(mes % 4 + 6) / 10, accessibilityLabel: FormatoData.nomeDoMesInicial(mes),
                                testID: "mes_\(mes)"
                            )
                        },
                        selection: $mes, summary: "Resumo", summaryTestID: "resumo",
                        groupLabel: "Escolha um mês", groupTestID: "meses"
                    )
                    ValueRow(title: "Passagens aéreas", value: "R$ 48,1 mil", proportion: .init(fraction: 0.43, fill: .accent),
                             accessibilityLabel: "Passagens aéreas, 48,1 mil reais, 43% da cota")
                    ValueRow(title: "Agência Voa Mais Ltda", titleBold: true, detail: "Passagens · 31 notas", value: "R$ 29,7 mil",
                             showsDivider: true, accessibilityLabel: "Agência Voa Mais Ltda, passagens, 31 notas, 29,7 mil reais")
                    ExternalLinkRow("Ver as 214 notas na Câmara") {}
                    ProportionBar(fraction: 0.37, height: 12, track: .segment, accessibilityLabel: "37% do valor empenhado em emendas já foi pago")
                    AdaptiveGrid {
                        ValueTile(caption: "Eleição 2022", value: "R$ 980 mil", accessibilityLabel: "980 mil reais, declarado ao TSE na eleição de 2022")
                        ValueTile(caption: "Eleição 2026", value: "R$ 1,24 mi", accessibilityLabel: "1,24 milhão de reais, declarado ao TSE na eleição de 2026")
                    }
                    NoteCard(overline: "Como ler", text: "Cota não é salário.")
                }
                .padding()
            }
            .background(Color.ds(DSColor.bgSurface))
        }
    }
    return Demo()
}
