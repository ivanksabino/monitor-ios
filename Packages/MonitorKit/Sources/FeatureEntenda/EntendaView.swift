import DesignSystem
import Domain
import Routing
import SwiftUI

/// Aba Entenda (telas/04-entenda.md). View burra: lê `viewModel.state` e manda ações.
///
/// Acessibilidade (a11y-nativo.md): "Entenda" = h1 sem foco forçado; cada card tem **um** h2 com overline + nome
/// ("Executivo: Presidência da República"); cada bloco é **um** elemento "Faz: …" (rótulo em caixa alta só no
/// visual); segmentado Federal/Estadual/Municipal no contrato de abas, e ao trocar o foco **fica** nele (os cards
/// trocam embaixo sem roubar foco nem anunciar); mito = h2 "Mito ou verdade? …" + resposta; "Para saber mais" com
/// h2 só para o leitor e uma parada (botão) por linha; letra do poder, chevrons e borda tracejada fora da árvore.
public struct EntendaView: View {
    @State private var viewModel: EntendaViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(viewModel: EntendaViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cabecalho(state)
                conteudo(state)
                    .padding(.horizontal, DSSpace.md)
                    .padding(.top, DSSpace.md)
                    .padding(.bottom, DSSpace.lg)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .refreshable { await viewModel.send(.puxouParaAtualizar) }
        // Raiz da aba: o h1 do conteúdo faz o papel do título; o título da barra só nomeia o Voltar da leitura.
        .navigationTitle(Text(verbatim: L10n.tr("entenda.titulo")))
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.send(.apareceu) }
        .task(id: viewModel.esferaPedida) {
            if let esfera = viewModel.esferaPedida { await viewModel.send(.recebeuEsferaDoLink(esfera)) }
        }
    }

    // MARK: - Cabeçalho

    private func cabecalho(_ state: EntendaViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                SectionHeader(L10n.tr("entenda.titulo"), level: .h1)
                    .accessibilityIdentifier("entenda_titulo")
                Text(verbatim: L10n.tr("entenda.subtitulo"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("entenda_subtitulo")
            }
            SegmentedTabs(
                Esfera.allCases.map { TabOption(id: $0, title: EntendaTextos.esfera($0), testID: "entenda_esfera_\($0.rawValue)") },
                selection: Binding(get: { viewModel.state.esfera }, set: { enviar(.tocouEsfera($0)) }),
                accessibilityLabel: L10n.tr("entenda.esfera.grupo")
            )
            if state.conteudo != nil {
                linhaDeContexto
            }
        }
        .padding(.horizontal, DSSpace.lg)
        .padding(.top, DSSpace.lg)
        .padding(.bottom, DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            // `bg/surface` sobe por trás da status bar e do puxar para atualizar (só visual).
            Color.ds(DSColor.bgSurface)
                .frame(height: 2_000)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.ds(DSColor.lineBorder))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    /// "**Paraíba.** Aqui é para entender e saber onde cobrar. …": um elemento só.
    private var linhaDeContexto: some View {
        let nota = viewModel.esferaAtual?.nota ?? ""
        let onde = Text(verbatim: EntendaTextos.ondeComPonto(viewModel.onde))
            .bold()
            .foregroundStyle(Color.ds(DSColor.textInk))
        let resto = Text(verbatim: nota.isEmpty ? "" : " \(nota)")
            .foregroundStyle(Color.ds(DSColor.textMuted))
        return Text("\(onde)\(resto)")
            .dsFont(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: viewModel.contexto))
            .accessibilityIdentifier("entenda_contexto")
    }

    // MARK: - Conteúdo

    @ViewBuilder
    private func conteudo(_ state: EntendaViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            if state.mostrandoDadosSalvos {
                avisoDadosSalvos
            }
            switch state.status {
            case .carregando:
                esqueleto
            case .erro:
                erro
            case .conteudo:
                cards
                if let mito = viewModel.esferaAtual?.mito {
                    CardMito(mito: mito)
                }
                if let leituras = state.conteudo?.leituras, !leituras.isEmpty {
                    paraSaberMais(leituras)
                }
            }
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            ForEach(viewModel.cartoes) { cartao in
                if cartao.existe {
                    CardPoder(cartao: cartao) { enviar(.tocouLinkDoPoder(cartao.poder)) }
                } else {
                    CardPoderAusente(cartao: cartao)
                }
            }
        }
        // Os cards trocam com a esfera; sem animação com Reduzir movimento (a11y-nativo §15).
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: viewModel.state.esfera)
    }

    private func paraSaberMais(_ leituras: [LeituraResumo]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(leituras.enumerated()), id: \.element.id) { indice, leitura in
                if indice > 0 { DivisoriaDeLinha() }
                Button { enviar(.tocouLeitura(leitura.id)) } label: {
                    HStack(spacing: DSSpace.md) {
                        Text(verbatim: leitura.titulo)
                            .dsFont(.label)
                            .foregroundStyle(Color.ds(DSColor.textInk))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color.ds(DSColor.textMuted))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, DSSpace.lg)
                    .padding(.vertical, DSSpace.sm)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: leitura.titulo))
                .accessibilityIdentifier("entenda_leitura_\(leitura.id)")
            }
        }
        .cardEntenda()
        // A seção não tem título visível no protótipo, mas fica no rotor de títulos (a11y-nativo §2).
        .visuallyHiddenHeading(L10n.tr("entenda.saber_mais"), level: .h2)
    }

    // MARK: - Estados

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: L10n.tr("entenda.carregando")) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: DSSpace.md) {
                        HStack(spacing: DSSpace.md) {
                            SkeletonBlock(width: 40, height: 40, cornerRadius: DSRadius.md)
                            VStack(alignment: .leading, spacing: DSSpace.xs) {
                                SkeletonBlock(width: 90, height: 12)
                                SkeletonBlock(width: 200, height: 20)
                            }
                        }
                        SkeletonBlock(height: 14)
                        SkeletonBlock(height: 14)
                        SkeletonBlock(width: 220, height: 14)
                        SkeletonBlock(height: 72, cornerRadius: DSRadius.md)
                    }
                    .padding(DSSpace.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardEntenda()
                }
            }
        }
        .accessibilityIdentifier("entenda_carregando")
    }

    private var erro: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: L10n.tr("entenda.erro"))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("entenda_erro")
            PrimaryButton(L10n.tr("entenda.tentar_de_novo"), systemImage: "arrow.clockwise") { enviar(.tocouTentarDeNovo) }
                .accessibilityIdentifier("entenda_erro_tentar")
        }
        .padding(DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardEntenda()
    }

    private var avisoDadosSalvos: some View {
        AvisoDadosSalvos(testID: "entenda_dados_salvos")
    }

    private func enviar(_ action: EntendaViewModel.Action) {
        Task { await viewModel.send(action) }
    }
}

// MARK: - Cards

/// Card de um poder que existe: letra decorativa + h2 (overline + nome) + "quem" + blocos rotulados + link opcional.
struct CardPoder: View {
    let cartao: CartaoDoPoder
    let tocouLink: () -> Void
    @ScaledMetric(relativeTo: .title3) private var lado: CGFloat = 40

    var body: some View {
        let id = "entenda_poder_\(cartao.poder.rawValue)"
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: DSSpace.md) {
                Text(verbatim: EntendaTextos.letra(cartao.poder))
                    .dsFont(.headline)
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .frame(width: lado, height: lado)
                    .background(Color.ds(DSColor.bgCanvas), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: EntendaTextos.poder(cartao.poder).uppercased(with: Locale(identifier: "pt_BR")))
                        .dsFont(.overline)
                        .foregroundStyle(Color.ds(DSColor.accent))
                    Text(verbatim: cartao.nome)
                        .dsFont(.cardTitle)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Overline + nome = um cabeçalho só: "Executivo: Presidência da República".
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: EntendaTextos.cabecalho(cartao)))
            .heading(.h2)
            .accessibilityIdentifier(id)

            if !cartao.quem.isEmpty {
                Text(verbatim: cartao.quem)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, DSSpace.xs)
                    .accessibilityIdentifier("\(id)_quem")
            }

            VStack(alignment: .leading, spacing: DSSpace.md) {
                ForEach(Array(cartao.blocosAbertos.enumerated()), id: \.offset) { _, bloco in
                    BlocoRotulado(bloco: bloco, testID: "\(id)_\(bloco.tipo.texto)")
                }
            }
            .padding(.top, DSSpace.md)

            let naCaixa = cartao.blocosNaCaixa
            if !naCaixa.isEmpty {
                VStack(alignment: .leading, spacing: DSSpace.md) {
                    ForEach(Array(naCaixa.enumerated()), id: \.offset) { _, bloco in
                        BlocoRotulado(bloco: bloco, testID: "\(id)_\(bloco.tipo.texto)")
                    }
                }
                .padding(DSSpace.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.ds(DSColor.bgCanvas), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
                .padding(.top, DSSpace.md)
            }

            if let link = cartao.linkExplorar {
                Button(action: tocouLink) {
                    HStack(spacing: DSSpace.xs) {
                        Text(verbatim: link)
                            .dsFont(.label)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: link))
                .accessibilityIdentifier("\(id)_link")
                .padding(.top, DSSpace.xs)
            }
        }
        .padding(.horizontal, DSSpace.lg)
        .padding(.top, DSSpace.lg)
        .padding(.bottom, cartao.linkExplorar == nil ? DSSpace.lg : DSSpace.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardEntenda()
    }
}

/// Card tracejado "não existe" (ex.: Judiciário municipal): sem letra; h2 (overline + nome), texto e "Você pode: …".
struct CardPoderAusente: View {
    let cartao: CartaoDoPoder

    var body: some View {
        let id = "entenda_poder_\(cartao.poder.rawValue)"
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: EntendaTextos.poder(cartao.poder).uppercased(with: Locale(identifier: "pt_BR")))
                    .dsFont(.overline)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                Text(verbatim: cartao.nome)
                    .dsFont(.cardTitle)
                    .foregroundStyle(Color.ds(DSColor.textInk))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: EntendaTextos.cabecalho(cartao)))
            .heading(.h2)
            .accessibilityIdentifier(id)

            if !cartao.quem.isEmpty {
                Text(verbatim: cartao.quem)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("\(id)_quem")
            }

            ForEach(Array(cartao.blocos.enumerated()), id: \.offset) { _, bloco in
                if bloco.tipo == .vocePode {
                    // "Você pode:" em negrito accent, na mesma linha do texto; um elemento.
                    let rotulo = Text(verbatim: "\(EntendaTextos.rotulo(.vocePode)):")
                        .bold()
                        .foregroundStyle(Color.ds(DSColor.accent))
                    let texto = Text(verbatim: " \(bloco.texto)")
                        .foregroundStyle(Color.ds(DSColor.textBody))
                    Text("\(rotulo)\(texto)")
                        .dsFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: EntendaTextos.bloco(bloco)))
                        .accessibilityIdentifier("\(id)_\(bloco.tipo.texto)")
                } else {
                    // Sem rótulo visível no card tracejado: o leitor ouve só o texto.
                    Text(verbatim: bloco.texto)
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("\(id)_\(bloco.tipo.texto)")
                }
            }
        }
        .padding(DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            // Borda tracejada: decorativa (o nome "Não existe…" já diz).
            RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                .strokeBorder(Color.ds(DSColor.graphNeutral), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .accessibilityHidden(true)
        }
    }
}

/// Bloco rotulado ("FAZ" + texto): **um** elemento "Faz: Executa as políticas nacionais…". O rótulo aparece em
/// caixa alta, mas o leitor ouve a palavra normal (não soletrada).
struct BlocoRotulado: View {
    let bloco: BlocoPoder
    let testID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: EntendaTextos.rotulo(bloco.tipo).uppercased(with: Locale(identifier: "pt_BR")))
                .dsFont(.overline)
                .foregroundStyle(Color.ds(Self.corDoRotulo(bloco.tipo)))
            Text(verbatim: bloco.texto)
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textBody))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: EntendaTextos.bloco(bloco)))
        .accessibilityIdentifier(testID)
    }

    /// "Não faz" em `text/warning` (D-34); "Você pode" em accent; os outros em `text/ink`. A cor não carrega sentido
    /// sozinha: o rótulo está escrito.
    static func corDoRotulo(_ tipo: BlocoPoder.Tipo) -> ColorToken {
        switch tipo {
        case .naoFaz: DSColor.textWarning
        case .vocePode: DSColor.accent
        default: DSColor.textInk
        }
    }
}

/// "Mito ou verdade?": card escuro (`bg/inverse`, D-34) com texto `data/ink` (overline em `data/muted`). Overline +
/// pergunta = um h2; a resposta vem logo depois. No escuro o card leva borda 1 em `graph/neutral` (D-34). Contraste ≥ 4,5:1 nos
/// dois temas (medido em `TokensTests`).
struct CardMito: View {
    let mito: Mito
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(verbatim: EntendaTextos.mitoOverline.uppercased(with: Locale(identifier: "pt_BR")))
                    .dsFont(.overline)
                    .foregroundStyle(Color.ds(DSColor.dataMuted))
                Text(verbatim: mito.pergunta)
                    .dsFont(.headline)
                    .foregroundStyle(Color.ds(DSColor.dataInk))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: EntendaTextos.mito(mito)))
            .heading(.h2)
            .accessibilityIdentifier("entenda_mito")
            Text(verbatim: mito.resposta)
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.dataInk))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("entenda_mito_resposta")
        }
        .padding(DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ds(DSColor.bgInverse), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        .overlay {
            // Só no escuro (D-34): o card fica um degrau acima do fundo e a borda `graph/neutral` separa (decorativa).
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.graphNeutral), lineWidth: 1)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Aviso "Mostrando dados salvos" (ícone decorativo + texto, um elemento), como no Explorar e no Perfil (D-17).
struct AvisoDadosSalvos: View {
    let testID: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
            Image(systemName: "icloud.slash")
                .accessibilityHidden(true)
            Text(verbatim: L10n.tr("entenda.dados_salvos"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .dsFont(.caption)
        .foregroundStyle(Color.ds(DSColor.textBody))
        .padding(.horizontal, DSSpace.md)
        .padding(.vertical, DSSpace.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ds(DSColor.segmentTrack), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(testID)
    }
}

/// Divisória entre linhas de um card (decorativa).
struct DivisoriaDeLinha: View {
    var body: some View {
        Rectangle()
            .fill(Color.ds(DSColor.lineBorder))
            .frame(height: 1)
            .padding(.leading, DSSpace.lg)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Card do Entenda: `bg/surface`, raio 16, borda `line/border`.
    func cardEntenda() -> some View {
        background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.lineBorder))
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
    }
}
