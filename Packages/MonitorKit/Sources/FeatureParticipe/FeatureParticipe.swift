import DesignSystem
import Foundation
import Routing
import SwiftUI

/// O que o FeatureParticipe precisa que o App monte (o App implementa no `AppFactory`).
@MainActor
public protocol ParticipeFactory {
    /// Raiz da aba Participe.
    func makeParticipe(router: Router) -> ParticipeView
}

/// Aba Participe (telas/06-participe.md), "Em breve" no MVP. View burra: lê o ViewModel e manda ações.
///
/// Acessibilidade (a11y-nativo.md): "Participe" = h1 sem foco forçado; "Consultas sobre os projetos" e "Mais jeitos
/// de agir" = h2; o card "Em breve" não é botão e cada parágrafo é um elemento (o chip "Em breve" é decorativo: o
/// título já diz). Cada canal oficial é **um** link com o texto visível primeiro e "Abre fora do app" no fim (D-33);
/// ícone de link externo fora da árvore.
public struct ParticipeView: View {
    @State private var viewModel: ParticipeViewModel
    @Environment(\.openURL) private var openURL

    public init(viewModel: ParticipeViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.xl) {
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    SectionHeader(L10n.tr("participe.titulo"), level: .h1)
                        .accessibilityIdentifier("participe_titulo")
                    Text(verbatim: L10n.tr("participe.subtitulo"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("participe_subtitulo")
                }
                cardEmBreve
                maisJeitos
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.top, DSSpace.lg)
            .padding(.bottom, DSSpace.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        // Raiz da aba: o h1 do conteúdo faz o papel do título.
        .navigationTitle(Text(verbatim: L10n.tr("participe.titulo")))
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.send(.apareceu) }
        .onChange(of: viewModel.efeitos) { _, novos in
            guard !novos.isEmpty else { return }
            for efeito in viewModel.consumirEfeitos() {
                switch efeito {
                case .abrirNoNavegador(let url): openURL(url)
                }
            }
        }
    }

    // MARK: - Card "Em breve"

    private var cardEmBreve: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: L10n.tr("participe.em_breve.chip"))
                .dsFont(.chip)
                .foregroundStyle(Color.ds(DSColor.accent))
                .padding(.horizontal, DSSpace.chipHorizontal)
                .padding(.vertical, DSSpace.xs)
                .background(Color.ds(DSColor.segmentTrack), in: Capsule())
                .accessibilityHidden(true)
            Text(verbatim: L10n.tr("participe.em_breve.titulo"))
                .dsFont(.cardTitle)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .heading(.h2)
                .accessibilityIdentifier("participe_em_breve")
            Text(verbatim: L10n.tr("participe.em_breve.texto"))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textBody))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("participe_em_breve_texto")
            Text(verbatim: L10n.tr("participe.em_breve.nota"))
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("participe_em_breve_nota")
        }
        .padding(DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardParticipe()
    }

    // MARK: - Mais jeitos de agir

    private var maisJeitos: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            SectionHeader(L10n.tr("participe.mais_jeitos"), level: .h2, style: .overline)
                .accessibilityIdentifier("participe_mais_jeitos_titulo")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(LinkParticipe.allCases.enumerated()), id: \.element) { indice, link in
                    if indice > 0 {
                        Rectangle()
                            .fill(Color.ds(DSColor.lineBorder))
                            .frame(height: 1)
                            .padding(.leading, DSSpace.lg)
                            .accessibilityHidden(true)
                    }
                    linha(link)
                }
            }
            .cardParticipe()
        }
    }

    private func linha(_ link: LinkParticipe) -> some View {
        let titulo = ParticipeTextos.titulo(link)
        let nome = ParticipeTextos.nome(link)
        return Button { Task { await viewModel.send(.tocouLink(link)) } } label: {
            HStack(alignment: .top, spacing: DSSpace.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: titulo)
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: ParticipeTextos.subtitulo(link))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.md)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: nome))
        // Controle por Voz: o texto visível sozinho também aciona (WCAG 2.5.3).
        .accessibilityInputLabels([Text(verbatim: titulo), Text(verbatim: nome)])
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("participe_link_\(link.rawValue)")
    }
}

/// Textos da aba Participe. Ficam fora da View para os testes conferirem sem renderizar.
enum ParticipeTextos {
    static func titulo(_ link: LinkParticipe) -> String {
        switch link {
        case .camara: L10n.tr("participe.link.camara.titulo")
        case .senado: L10n.tr("participe.link.senado.titulo")
        }
    }

    static func subtitulo(_ link: LinkParticipe) -> String {
        switch link {
        case .camara: L10n.tr("participe.link.camara.subtitulo")
        case .senado: L10n.tr("participe.link.senado.subtitulo")
        }
    }

    /// Nome do link (D-33): texto visível primeiro, aviso no fim. "Opinar na enquete oficial da Câmara. Cada projeto
    /// tem a sua, no site da Câmara. Abre fora do app".
    static func nome(_ link: LinkParticipe) -> String {
        FormatoLinkExterno.nome("\(titulo(link)). \(subtitulo(link))")
    }
}

extension View {
    /// Card da aba Participe: `bg/surface`, raio 16, borda `line/border`.
    func cardParticipe() -> some View {
        background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.lineBorder))
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
    }
}

/// Strings do FeatureParticipe, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}
