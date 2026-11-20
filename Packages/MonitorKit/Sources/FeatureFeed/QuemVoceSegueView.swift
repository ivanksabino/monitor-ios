import DesignSystem
import Domain
import SwiftUI

/// Aba Início (telas/01-perfil.md, "Casca do app"): título h1 "Quem você segue" e a lista de seguidos.
///
/// Acessibilidade (a11y-nativo.md): o título é h1 sem foco forçado; cada linha é **um** botão com o nome
/// completo ("Ana Ribeiro, Deputada federal, PEX, Paraíba"); avatar e chevron são decorativos.
public struct QuemVoceSegueView: View {
    @State private var viewModel: QuemVoceSegueViewModel

    public init(viewModel: QuemVoceSegueViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SectionHeader(L10n.tr("inicio.titulo"), level: .h1, style: .title)
                    .accessibilityIdentifier("inicio_titulo")

                if state.carregando {
                    esqueleto
                } else if let erro = state.erro {
                    erroSemLista(erro)
                } else if state.pessoas.isEmpty {
                    Text(verbatim: L10n.tr("inicio.vazio"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("inicio_vazio")
                } else {
                    LazyVStack(spacing: DSSpace.sm) {
                        ForEach(state.pessoas) { pessoa in
                            LinhaPessoa(pessoa: pessoa) {
                                Task { await viewModel.send(.tocouPessoa(pessoa.id)) }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DSSpace.lg)
        }
        .background(Color.ds(DSColor.bgCanvas))
        // Raiz da aba: o h1 do conteúdo faz o papel do título; a barra só aparece nas telas empilhadas.
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.send(.apareceu) }
    }

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: L10n.tr("inicio.carregando")) {
            VStack(spacing: DSSpace.sm) {
                ForEach(0..<3, id: \.self) { _ in
                    SkeletonBlock(height: 72, cornerRadius: DSRadius.card)
                }
            }
        }
        .accessibilityIdentifier("inicio_carregando")
    }

    private func erroSemLista(_ erro: AppError) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: QuemVoceSegueViewModel.mensagem(erro))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("inicio_erro")
            if erro.permiteTentarDeNovo {
                PrimaryButton(L10n.tr("inicio.tentar_de_novo"), systemImage: "arrow.clockwise") {
                    Task { await viewModel.send(.tocouTentarDeNovo) }
                }
                .accessibilityIdentifier("inicio_erro_tentar")
            }
        }
    }
}

/// Uma pessoa seguida: avatar (decorativo) + nome + "Deputada federal · PEX · Paraíba". A linha inteira é um botão.
struct LinhaPessoa: View {
    let pessoa: PessoaResumo
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DSSpace.md) {
                InitialsAvatar(pessoa.iniciais, size: 44)
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    Text(verbatim: pessoa.nome)
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: Self.subtitulo(pessoa))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
            }
            .padding(DSSpace.md)
            .frame(minHeight: DSTouch.minimum)
            .background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.lineBorder))
            }
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        // Um stop por pessoa (o Button já junta os filhos e tem o traço de botão), com o texto completo
        // falado sem os pontos médios (a11y-nativo §3 e §7). Avatar e chevron já estão fora da árvore.
        .accessibilityLabel(Text(verbatim: Self.label(pessoa)))
        .accessibilityIdentifier("inicio_pessoa_\(pessoa.id.rawValue)")
    }

    /// "Deputada federal · PEX · Paraíba".
    static func subtitulo(_ pessoa: PessoaResumo) -> String {
        FormatoParlamentar.subtitulo(cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
    }

    /// "Ana Ribeiro, Deputada federal, PEX, Paraíba".
    static func label(_ pessoa: PessoaResumo) -> String {
        FormatoParlamentar.label(nome: pessoa.nome, cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
    }
}
