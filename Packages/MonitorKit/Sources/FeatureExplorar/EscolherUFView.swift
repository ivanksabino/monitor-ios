import DesignSystem
import Domain
import SwiftUI

/// Sheet "Seu estado": as 27 UFs por nome ("Acre" … "Tocantins"), cada uma um botão com o estado selecionado na
/// semântica (`.isSelected`, nunca no label). Tocar escolhe e fecha. A sheet do sistema já prende o foco
/// (a11y-nativo §11); ao fechar, o Explorar devolve o foco ao "Mudar estado".
public struct EscolherUFView: View {
    private let ufAtual: String
    private let escolher: (String) -> Void
    private let fechar: () -> Void

    public init(ufAtual: String, escolher: @escaping (String) -> Void, fechar: @escaping () -> Void) {
        self.ufAtual = ufAtual
        self.escolher = escolher
        self.fechar = fechar
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(L10n.tr("explorar.uf.sheet.titulo"), level: .h1)
                        .accessibilityIdentifier("uf_sheet_titulo")
                        .padding(.horizontal, DSSpace.lg)
                        .padding(.bottom, DSSpace.sm)
                    ForEach(UnidadeFederativa.siglas, id: \.self) { uf in
                        linha(uf)
                        DivisoriaDeLinha()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, DSSpace.sm)
            }
            .background(Color.ds(DSColor.bgSurface))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: fechar) {
                        Text(verbatim: L10n.tr("explorar.uf.sheet.fechar"))
                            .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("uf_sheet_fechar")
                }
            }
        }
    }

    private func linha(_ uf: String) -> some View {
        let selecionada = uf == ufAtual
        return Button { escolher(uf) } label: {
            HStack(spacing: DSSpace.md) {
                Text(verbatim: FormatoParlamentar.uf(uf))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if selecionada {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.ds(DSColor.accent))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
        .accessibilityIdentifier("uf_\(uf)")
    }
}
