import DesignSystem
import Domain
import SwiftUI

/// Linha de pessoa do Explorar (card da bancada, busca, tela Bancada): avatar de iniciais (decorativo) + nome +
/// "Deputada federal · PEX" (com a UF na busca) + à direita a presença em serifa ("92%") e o rótulo "presença".
///
/// A linha inteira é **um** botão (a11y-nativo §3): "Ana Ribeiro, Deputada federal, PEX, 92% de presença".
/// Em tamanho de acessibilidade a presença desce para debaixo do subtítulo (nada corta, §13).
struct LinhaPessoaExplorar: View {
    let item: PessoaComPresenca
    let comUF: Bool
    let testID: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .center, spacing: DSSpace.md) {
                InitialsAvatar(item.pessoa.iniciais, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.pessoa.nome)
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: ExplorarTextos.subtitulo(item.pessoa, comUF: comUF))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                    if dynamicTypeSize.isAccessibilitySize, let pct = item.presencaPct {
                        presenca(pct, alinhamento: .leading)
                            .padding(.top, DSSpace.xs)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                if !dynamicTypeSize.isAccessibilitySize, let pct = item.presencaPct {
                    presenca(pct, alinhamento: .trailing)
                }
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Um stop por pessoa, texto completo sem os pontos médios; avatar já está fora da árvore.
        .accessibilityLabel(Text(verbatim: ExplorarTextos.label(item, comUF: comUF)))
        .accessibilityIdentifier(testID)
    }

    private func presenca(_ pct: Int, alinhamento: HorizontalAlignment) -> some View {
        VStack(alignment: alinhamento, spacing: 0) {
            Text(verbatim: ExplorarTextos.presencaValor(pct))
                .dsFont(.cardTitle)
                .foregroundStyle(Color.ds(DSColor.textInk))
            Text(verbatim: ExplorarTextos.presencaRotulo)
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
        }
        .fixedSize()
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
    /// Card do Explorar: `bg/surface`, raio 16, borda `line/border`.
    func cardExplorar() -> some View {
        background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.lineBorder))
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
    }
}
