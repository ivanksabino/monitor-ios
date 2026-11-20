import SwiftUI

// PostRenderer (contracts/arquitetura.md §7): casca do card + blocos. O DesignSystem não conhece o Domain;
// a feature converte `Post` em `PostCardModel`.

/// Tipo do post no DesignSystem (mesmo nome do Android: `PostTipo`).
public enum PostTipo: Sendable, Hashable {
    case apresentou
    case votou
    case gastou
    case discursou
    /// Tipo que o app não conhece: vira `GenericPostCard` (o app não quebra).
    case desconhecido(String)
}

/// Bloco de conteúdo de um post (mesmo nome do Android: `PostBloco`).
public enum PostBloco: Sendable, Hashable {
    case placar(sim: Int, nao: Int, abstencao: Int)
    case valorDestaque(centavos: Int, rotulo: String)
    case fonte(texto: String, url: URL?)
    /// Bloco que o app não conhece: é ignorado na renderização.
    case desconhecido(String)
}

/// Conteúdo de um card de post, no formato do DesignSystem.
public struct PostCardModel: Sendable, Hashable, Identifiable {
    public let id: String
    public let tipo: PostTipo
    public let publicadoEm: Date
    public let titulo: String
    public let corpo: String
    public let blocos: [PostBloco]
    public let temExplicacao: Bool

    public init(
        id: String, tipo: PostTipo, publicadoEm: Date, titulo: String, corpo: String,
        blocos: [PostBloco] = [], temExplicacao: Bool = false
    ) {
        self.id = id
        self.tipo = tipo
        self.publicadoEm = publicadoEm
        self.titulo = titulo
        self.corpo = corpo
        self.blocos = blocos
        self.temExplicacao = temExplicacao
    }

    /// Blocos que o card desenha (desconhecidos saem).
    public var blocosRenderizaveis: [PostBloco] {
        blocos.filter { if case .desconhecido = $0 { false } else { true } }
    }

    /// Só os blocos de fonte (o card genérico mostra título + corpo + fonte).
    public var fontes: [PostBloco] {
        blocos.filter { if case .fonte = $0 { true } else { false } }
    }

    public var isTipoConhecido: Bool {
        if case .desconhecido = tipo { false } else { true }
    }
}

/// Textos e nomes acessíveis do card (a11y-nativo §7 e telas/01-perfil.md §9).
public enum PostCardAccessibility {
    /// Texto do chip de tipo ("Apresentou projeto"); `nil` para tipo desconhecido.
    public static func tipoTitulo(_ tipo: PostTipo) -> String? {
        switch tipo {
        case .apresentou: L10n.tr("post.tipo.apresentou")
        case .votou: L10n.tr("post.tipo.votou")
        case .gastou: L10n.tr("post.tipo.gastou")
        case .discursou: L10n.tr("post.tipo.discursou")
        case .desconhecido: nil
        }
    }

    static func chipTone(_ tipo: PostTipo) -> ChipTone {
        switch tipo {
        case .votou: .accent
        case .gastou: .gasto
        default: .neutral
        }
    }

    /// Nome do título (h3): "Apresentou projeto, 8 de março de 2027. Quer UBS abertas…".
    /// Chip e data não viram paradas próprias: entram aqui. Tipo desconhecido: "8 de março de 2027. Título".
    public static func headingLabel(_ model: PostCardModel, timeZone: TimeZone = FormatoData.fusoPadrao) -> String {
        let data = FormatoData.longa(model.publicadoEm, timeZone: timeZone)
        if let tipo = tipoTitulo(model.tipo) {
            return L10n.tr("post.titulo.label \(tipo) \(data) \(model.titulo)")
        }
        return L10n.tr("post.titulo.label.generico \(data) \(model.titulo)")
    }

    /// Link com contexto (WCAG 2.4.4): "Ver explicação: <título>".
    public static func explicacaoLabel(_ model: PostCardModel) -> String {
        L10n.tr("post.explicacao.label \(model.titulo)")
    }

    /// Nome de um bloco (um elemento por bloco). `nil` para bloco desconhecido (fora da árvore).
    public static func blocoLabel(_ bloco: PostBloco) -> String? {
        switch bloco {
        case let .placar(sim, nao, abstencao):
            let partes = [
                L10n.tr("post.placar.sim \(sim)"),
                L10n.tr("post.placar.nao \(nao)"),
                L10n.tr("post.placar.abstencao \(abstencao)"),
            ]
            let lista = listFormatter.string(from: partes) ?? partes.joined(separator: ", ")
            return L10n.tr("post.placar.label \(lista)")
        case let .valorDestaque(centavos, rotulo):
            return L10n.tr("post.valor.label \(rotulo) \(FormatoDinheiro.destaquePorExtenso(centavos: centavos))")
        case let .fonte(texto, _):
            return L10n.tr("post.fonte.label \(texto)")
        case .desconhecido:
            return nil
        }
    }

    private static var listFormatter: ListFormatter {
        let formatter = ListFormatter()
        formatter.locale = .ptBR
        return formatter
    }
}

// MARK: - Card

/// Card de post (`bg/surface`, raio 16, borda). Tipo desconhecido vira `GenericPostCard`.
///
/// Acessibilidade: o contêiner só agrupa (`.contain`, com `post_card_<id>`); paradas = título (h3, nome
/// composto), corpo, um por bloco e o link "Ver explicação: <título>" (`post_explicacao_<id>`).
public struct PostCard: View {
    private let model: PostCardModel
    private let timeZone: TimeZone
    private let onVerExplicacao: () -> Void

    public init(_ model: PostCardModel, timeZone: TimeZone = FormatoData.fusoPadrao, onVerExplicacao: @escaping () -> Void = {}) {
        self.model = model
        self.timeZone = timeZone
        self.onVerExplicacao = onVerExplicacao
    }

    public var body: some View {
        if model.isTipoConhecido {
            PostCardShell(model: model, timeZone: timeZone, blocos: model.blocosRenderizaveis, onVerExplicacao: onVerExplicacao)
        } else {
            GenericPostCard(model, timeZone: timeZone, onVerExplicacao: onVerExplicacao)
        }
    }
}

/// Card de post de tipo desconhecido: título + corpo + fonte, sem chip.
public struct GenericPostCard: View {
    private let model: PostCardModel
    private let timeZone: TimeZone
    private let onVerExplicacao: () -> Void

    public init(_ model: PostCardModel, timeZone: TimeZone = FormatoData.fusoPadrao, onVerExplicacao: @escaping () -> Void = {}) {
        self.model = model
        self.timeZone = timeZone
        self.onVerExplicacao = onVerExplicacao
    }

    public var body: some View {
        PostCardShell(model: model, timeZone: timeZone, blocos: model.fontes, onVerExplicacao: onVerExplicacao)
    }
}

/// Casca comum: cabeçalho (chip + data), título, corpo, blocos e link.
struct PostCardShell: View {
    let model: PostCardModel
    let timeZone: TimeZone
    let blocos: [PostBloco]
    let onVerExplicacao: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            header
            Text(verbatim: model.titulo)
                .dsFont(.cardTitle)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: PostCardAccessibility.headingLabel(model, timeZone: timeZone)))
                .heading(.h3)
            if !model.corpo.isEmpty {
                Text(verbatim: model.corpo)
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(blocos.enumerated()), id: \.offset) { _, bloco in
                PostBlockView(bloco: bloco)
            }
            if model.temExplicacao {
                explicacaoLink
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DSSpace.lg)
        .background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                .strokeBorder(Color.ds(DSColor.lineBorder), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post_card_\(model.id)")
    }

    /// Chip do tipo + data curta. Fora da árvore: os dois já estão no nome do título.
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
            if let tipo = PostCardAccessibility.tipoTitulo(model.tipo) {
                Chip(tipo, tone: PostCardAccessibility.chipTone(model.tipo), weight: .bold)
            }
            Spacer(minLength: 0)
            Text(verbatim: FormatoData.curta(model.publicadoEm, timeZone: timeZone))
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
        }
        .accessibilityHidden(true)
    }

    private var explicacaoLink: some View {
        Button(action: onVerExplicacao) {
            HStack(spacing: DSSpace.xs) {
                Text(verbatim: L10n.tr("post.explicacao.titulo"))
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .dsFont(.label)
            .foregroundStyle(Color.ds(DSColor.accent))
            .frame(minHeight: DSTouch.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: PostCardAccessibility.explicacaoLabel(model)))
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("post_explicacao_\(model.id)")
    }
}

// MARK: - Blocos

struct PostBlockView: View {
    let bloco: PostBloco
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch bloco {
        case let .placar(sim, nao, abstencao):
            placar(sim: sim, nao: nao, abstencao: abstencao)
        case let .valorDestaque(centavos, rotulo):
            valorDestaque(centavos: centavos, rotulo: rotulo)
        case let .fonte(texto, url):
            fonte(texto: texto, url: url)
        case .desconhecido:
            EmptyView()
        }
    }

    /// Placar: números com rótulo escrito (cor nunca sozinha) + barra proporcional decorativa.
    /// O número é texto `text/ink` (contraste AA); a cor de cada lado só aparece no marcador e na barra.
    private func placar(sim: Int, nao: Int, abstencao: Int) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            AdaptiveStack(spacing: DSSpace.lg) {
                ForEach(PlacarItem.itens(sim: sim, nao: nao, abstencao: abstencao), id: \.self) { item in
                    placarItem(item)
                }
            }
            PlacarBar(sim: sim, nao: nao, abstencao: abstencao)
                .frame(height: 6)
        }
        .padding(.top, DSSpace.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: PostCardAccessibility.blocoLabel(bloco) ?? ""))
    }

    private func placarItem(_ item: PlacarItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.xs) {
            Circle()
                .fill(Color.ds(item.marcador))
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                .accessibilityHidden(true)
            Text(verbatim: item.numero)
                .dsFont(.label)
                .foregroundStyle(Color.ds(PlacarItem.corDoNumero))
            Text(verbatim: item.titulo)
                .dsFont(.caption)
                .foregroundStyle(Color.ds(PlacarItem.corDoTitulo))
        }
    }

    private func valorDestaque(centavos: Int, rotulo: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: FormatoDinheiro.destaque(centavos: centavos))
                .dsFont(.stat)
                .foregroundStyle(Color.ds(DSColor.signalGasto))
            Text(verbatim: rotulo)
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: PostCardAccessibility.blocoLabel(bloco) ?? ""))
    }

    @ViewBuilder
    private func fonte(texto: String, url: URL?) -> some View {
        let label = PostCardAccessibility.blocoLabel(bloco) ?? texto
        let visible = Text(verbatim: label)
            .dsFont(.caption)
            .fixedSize(horizontal: false, vertical: true)
        if let url {
            Button { openURL(url) } label: {
                visible
                    .underline()
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .frame(minHeight: DSTouch.minimum, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRemoveTraits(.isButton)
            .accessibilityAddTraits(.isLink)
        } else {
            visible.foregroundStyle(Color.ds(DSColor.textMuted))
        }
    }
}

/// Um lado do placar visível: número formatado em pt-BR ("1.234") + legenda com plural ("1 abstenção").
struct PlacarItem: Hashable {
    let numero: String
    let titulo: String
    /// Cor do marcador decorativo (a mesma do segmento da barra). Nunca usada em texto.
    let marcador: ColorToken

    /// Cores de texto do placar (medidas em `TokensTests` contra `bg/surface`).
    static let corDoNumero = DSColor.textInk
    static let corDoTitulo = DSColor.textMuted

    static func itens(sim: Int, nao: Int, abstencao: Int) -> [PlacarItem] {
        [
            PlacarItem(numero: numero(sim), titulo: L10n.tr("post.placar.sim.titulo"), marcador: DSColor.accent),
            PlacarItem(numero: numero(nao), titulo: L10n.tr("post.placar.nao.titulo"), marcador: DSColor.signalNao),
            PlacarItem(numero: numero(abstencao), titulo: abstencaoTitulo(abstencao), marcador: DSColor.graphNeutral),
        ]
    }

    /// "abstenção" só para exatamente 1. O String Catalog não aceita plural sem o número no texto, e o número
    /// aqui é um `Text` à parte (formatado com separador de milhar), então a escolha fica no código.
    static func abstencaoTitulo(_ valor: Int) -> String {
        valor == 1 ? L10n.tr("post.placar.abstencao.titulo.um") : L10n.tr("post.placar.abstencao.titulo")
    }

    static func numero(_ valor: Int) -> String {
        valor.formatted(.number.locale(.ptBR))
    }
}

/// Barra do placar (decorativa: os números escritos já dizem tudo).
private struct PlacarBar: View {
    let sim: Int
    let nao: Int
    let abstencao: Int

    var body: some View {
        GeometryReader { proxy in
            let total = max(sim + nao + abstencao, 1)
            HStack(spacing: 2) {
                segment(DSColor.accent, width: proxy.size.width * CGFloat(sim) / CGFloat(total))
                segment(DSColor.signalNao, width: proxy.size.width * CGFloat(nao) / CGFloat(total))
                segment(DSColor.graphNeutral, width: proxy.size.width * CGFloat(abstencao) / CGFloat(total))
            }
        }
        .accessibilityHidden(true)
    }

    private func segment(_ color: ColorToken, width: CGFloat) -> some View {
        Capsule().fill(Color.ds(color)).frame(width: max(width - 2, 0))
    }
}

// MARK: - Previews

#if DEBUG
enum PostCardPreviewData {
    static let data = Date(timeIntervalSince1970: 1_804_510_800)   // 8 de março de 2027, 10h em Brasília

    static let apresentou = PostCardModel(
        id: "post-9001", tipo: .apresentou, publicadoEm: data,
        titulo: "Quer UBS abertas até as 22h nas cidades maiores",
        corpo: "PL 2210/2027 vale para municípios com mais de 50 mil habitantes. Está na Comissão de Saúde.",
        blocos: [.fonte(texto: "Câmara dos Deputados", url: URL(string: "https://www.camara.leg.br"))]
    )
    static let votou = PostCardModel(
        id: "post-9002", tipo: .votou, publicadoEm: data.addingTimeInterval(2 * 86_400),
        titulo: "Votou sim no PL do transporte escolar rural", corpo: "",
        blocos: [.placar(sim: 312, nao: 120, abstencao: 4), .desconhecido("enquete")], temExplicacao: true
    )
    static let gastou = PostCardModel(
        id: "post-9003", tipo: .gastou, publicadoEm: data, titulo: "Gastou com divulgação do mandato",
        corpo: "Maior despesa do mês na cota parlamentar.",
        blocos: [.valorDestaque(centavos: 4_820_000, rotulo: "em março de 2027")]
    )
    static let generico = PostCardModel(
        id: "post-9004", tipo: .desconhecido("viajou"), publicadoEm: data,
        titulo: "Missão oficial em Genebra", corpo: "Viagem registrada no portal da Câmara.",
        blocos: [.fonte(texto: "Câmara dos Deputados", url: nil), .valorDestaque(centavos: 100, rotulo: "ignorado no genérico")]
    )
}

#Preview("PostCard — claro") {
    ScrollView {
        VStack(spacing: DSSpace.sm) {
            PostCard(PostCardPreviewData.apresentou)
            PostCard(PostCardPreviewData.votou)
            PostCard(PostCardPreviewData.gastou)
            PostCard(PostCardPreviewData.generico)
        }
        .padding(DSSpace.md)
    }
    .background(Color.ds(DSColor.bgCanvas))
}

#Preview("PostCard — escuro") {
    ScrollView {
        VStack(spacing: DSSpace.sm) {
            PostCard(PostCardPreviewData.votou)
            PostCard(PostCardPreviewData.gastou)
        }
        .padding(DSSpace.md)
    }
    .background(Color.ds(DSColor.bgCanvas))
    .preferredColorScheme(.dark)
}

#Preview("PostCard — AX5") {
    ScrollView {
        PostCard(PostCardPreviewData.votou).padding(DSSpace.md)
    }
    .background(Color.ds(DSColor.bgCanvas))
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
