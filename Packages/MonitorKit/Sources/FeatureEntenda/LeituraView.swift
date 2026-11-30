import DesignSystem
import Domain
import SwiftUI

/// Página de leitura "Para saber mais" (telas/04-entenda.md § Página de leitura): h1 com o título, seções em h2 com
/// parágrafos e itens de lista, rodapé "Fonte:" com links externos (abrem no navegador do sistema; nome
/// "Abre fora do app: <texto>") e "Atualizado em …". Voltar do sistema (o título "Entenda" aparece no Voltar).
/// Texto em `body` com Dynamic Type até AX5, sem corte e sem rolagem horizontal.
public struct LeituraView: View {
    /// Id da leitura (a factory e os testes conferem o destino por aqui).
    public let id: String
    @State private var viewModel: LeituraViewModel
    @Environment(\.openURL) private var openURL

    public init(viewModel: LeituraViewModel) {
        id = viewModel.id
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                switch state.status {
                case .carregando:
                    VisuallyHiddenHeading(L10n.tr("leitura.titulo_oculto"), level: .h1)
                        .accessibilityIdentifier("leitura_titulo")
                    esqueleto
                case .erro(let erro):
                    VisuallyHiddenHeading(L10n.tr("leitura.titulo_oculto"), level: .h1)
                        .accessibilityIdentifier("leitura_titulo")
                    erroView(erro)
                case .conteudo:
                    if let leitura = state.leitura {
                        conteudo(leitura, dadosSalvos: state.mostrandoDadosSalvos)
                    }
                }
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.top, DSSpace.sm)
            .padding(.bottom, DSSpace.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.send(.puxouParaAtualizar) }
        .task { await viewModel.send(.apareceu) }
    }

    @ViewBuilder
    private func conteudo(_ leitura: Leitura, dadosSalvos: Bool) -> some View {
        SectionHeader(leitura.titulo, level: .h1)
            .accessibilityIdentifier("leitura_titulo")
        if dadosSalvos {
            AvisoDadosSalvos(testID: "leitura_dados_salvos")
        }
        ForEach(Array(leitura.blocos.enumerated()), id: \.offset) { indice, bloco in
            switch bloco {
            case .titulo(let texto):
                SectionHeader(texto, level: .h2)
                    .padding(.top, indice == 0 ? 0 : DSSpace.sm)
                    .accessibilityIdentifier("leitura_secao_\(indice)")
            case .paragrafo(let texto):
                Text(verbatim: texto)
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("leitura_paragrafo_\(indice)")
            case .item(let texto):
                // Marcador decorativo; o item é uma parada com o texto.
                HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                    Text(verbatim: "•")
                        .accessibilityHidden(true)
                    Text(verbatim: texto)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textBody))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: texto))
                .accessibilityIdentifier("leitura_item_\(indice)")
            }
        }
        rodape(leitura)
    }

    private func rodape(_ leitura: Leitura) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            if !leitura.fontes.isEmpty {
                Text(verbatim: L10n.tr("leitura.fonte"))
                    .dsFont(.label)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: L10n.tr("leitura.fonte.cabecalho")))
                    .heading(.h2)
                    .accessibilityIdentifier("leitura_fonte_titulo")
                ForEach(Array(leitura.fontes.enumerated()), id: \.offset) { indice, fonte in
                    linhaFonte(fonte, testID: "leitura_fonte_\(indice + 1)")
                }
            }
            if let data = leitura.atualizadoEm {
                Text(verbatim: LeituraTextos.atualizado(data))
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, DSSpace.sm)
                    .accessibilityIdentifier("leitura_atualizado")
            }
        }
        .padding(.top, DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.ds(DSColor.lineBorder))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    /// Link externo: papel de link, nome "Abre fora do app: <texto>" (contrato 04); o texto visível também entra
    /// nos nomes do Controle por Voz (WCAG 2.5.3). Sem URL, só o texto.
    @ViewBuilder
    private func linhaFonte(_ fonte: Leitura.Fonte, testID: String) -> some View {
        if let url = fonte.url {
            let nome = LeituraTextos.fonte(fonte.texto)
            Button { openURL(url) } label: {
                HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                    Text(verbatim: fonte.texto)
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
            .accessibilityLabel(Text(verbatim: nome))
            .accessibilityInputLabels([Text(verbatim: fonte.texto), Text(verbatim: nome)])
            .accessibilityRemoveTraits(.isButton)
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier(testID)
        } else {
            Text(verbatim: fonte.texto)
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textBody))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(testID)
        }
    }

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: L10n.tr("leitura.carregando")) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SkeletonBlock(width: 260, height: 30)
                SkeletonBlock(width: 160, height: 20)
                SkeletonBlock(height: 16)
                SkeletonBlock(height: 16)
                SkeletonBlock(width: 200, height: 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("leitura_carregando")
    }

    private func erroView(_ erro: AppError) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: LeituraViewModel.mensagemDeErro(erro))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("leitura_erro")
            if erro.permiteTentarDeNovo {
                PrimaryButton(L10n.tr("entenda.tentar_de_novo"), systemImage: "arrow.clockwise") {
                    Task { await viewModel.send(.tocouTentarDeNovo) }
                }
                .accessibilityIdentifier("leitura_erro_tentar")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
