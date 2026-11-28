import DesignSystem
import Domain
import SwiftUI

/// Tela "Bancada" (Ver todos): h1 "Deputados federais da Paraíba", voltar do sistema e a lista completa paginada
/// com rodapé carregando / erro + "Tentar de novo" / fim ("Você viu os 12 deputados da Paraíba").
/// A próxima página não rouba foco nem anuncia (a11y-nativo §9).
public struct BancadaView: View {
    /// UF e casa desta tela (a factory e os testes conferem o destino por aqui).
    public let uf: String
    public let casa: Casa
    @State private var viewModel: BancadaViewModel

    public init(viewModel: BancadaViewModel) {
        uf = viewModel.uf
        casa = viewModel.casa
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SectionHeader(ExplorarTextos.tituloBancada(casa, uf: uf), level: .h1)
                    .accessibilityIdentifier("bancada_titulo")
                    .padding(.horizontal, DSSpace.lg)
                    .padding(.top, DSSpace.sm)
                    .padding(.bottom, DSSpace.md)
                conteudo(state)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.send(.puxouParaAtualizar) }
        .task { await viewModel.send(.apareceu) }
    }

    @ViewBuilder
    private func conteudo(_ state: BancadaViewModel.State) -> some View {
        if state.itens.isEmpty {
            switch state.paginacao {
            case .erro(_, primeiraPagina: true):
                VStack(alignment: .leading, spacing: DSSpace.md) {
                    Text(verbatim: L10n.tr("bancada.erro"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("bancada_erro")
                    PrimaryButton(L10n.tr("explorar.tentar_de_novo"), systemImage: "arrow.clockwise") { enviar(.tocouTentarDeNovo) }
                        .accessibilityIdentifier("bancada_erro_tentar")
                }
                .padding(.horizontal, DSSpace.lg)
            case .fim:
                Text(verbatim: L10n.tr("explorar.bancada.vazia"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DSSpace.lg)
                    .accessibilityIdentifier("bancada_vazia")
            default:
                esqueleto
            }
        } else {
            ForEach(state.itens) { item in
                LinhaPessoaExplorar(item: item, comUF: false, testID: "bancada_pessoa_\(item.id.rawValue)") {
                    enviar(.tocouPessoa(item.id))
                }
                .background(Color.ds(DSColor.bgSurface))
                .onAppear { enviar(.chegouPerto(item.id)) }
                DivisoriaDeLinha()
            }
            ListFooter(Self.rodape(state.paginacao), texts: rodapeTextos(state), testIDPrefix: "bancada") {
                enviar(.tocouTentarDeNovo)
            }
            .padding(.horizontal, DSSpace.lg)
        }
    }

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: L10n.tr("bancada.carregando")) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                ForEach(0..<6, id: \.self) { _ in
                    HStack(spacing: DSSpace.md) {
                        SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
                        VStack(alignment: .leading, spacing: DSSpace.xs) {
                            SkeletonBlock(width: 160, height: 16)
                            SkeletonBlock(width: 120, height: 12)
                        }
                    }
                }
            }
            .padding(.horizontal, DSSpace.lg)
        }
        .accessibilityIdentifier("bancada_carregando")
    }

    private func rodapeTextos(_ state: BancadaViewModel.State) -> ListFooterTexts {
        ListFooterTexts(
            carregando: L10n.tr("bancada.carregando_mais"),
            erro: L10n.tr("bancada.erro_pagina"),
            tentarDeNovo: L10n.tr("explorar.tentar_de_novo"),
            fim: ExplorarTextos.fimBancada(casa, quantidade: state.itens.count, uf: uf)
        )
    }

    private func enviar(_ action: BancadaViewModel.Action) {
        Task { await viewModel.send(action) }
    }

    static func rodape(_ status: StatusPagina) -> ListFooterState {
        switch status {
        case .ocioso: .ocioso
        case .carregandoPrimeira, .carregandoMais: .carregando
        case .erro: .erro
        case .fim: .fim
        }
    }
}

/// Tela "Em breve" (temas e listas do Explorar): h1 com o título recebido e o texto do contrato. Voltar do sistema.
public struct EmBreveView: View {
    public let titulo: String

    public init(titulo: String) {
        self.titulo = titulo
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SectionHeader(titulo, level: .h1)
                    .accessibilityIdentifier("em_breve_titulo")
                Text(verbatim: L10n.tr("em_breve.texto"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("em_breve_texto")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DSSpace.lg)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
    }
}
