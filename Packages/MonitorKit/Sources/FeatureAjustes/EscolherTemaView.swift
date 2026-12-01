import DesignSystem
import Domain
import SwiftUI

/// Sheet "Tema" (telas/05-voce.md § Seletor de tema): título h1 + "Fechar" e as três opções (Automático, Claro,
/// Escuro), cada uma um botão ≥ 48 com o estado selecionado na semântica (`.isSelected`, nunca no nome). Check
/// decorativo. Tocar escolhe, aplica na hora e fecha. A sheet do sistema prende o foco (a11y-nativo §11); ao fechar,
/// a aba Você devolve o foco ao botão "Tema".
public struct EscolherTemaView: View {
    private let temaAtual: TemaDoApp
    private let escolher: (TemaDoApp) -> Void
    private let fechar: () -> Void

    public init(temaAtual: TemaDoApp, escolher: @escaping (TemaDoApp) -> Void, fechar: @escaping () -> Void) {
        self.temaAtual = temaAtual
        self.escolher = escolher
        self.fechar = fechar
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(L10n.tr("voce.tema.sheet.titulo"), level: .h1)
                        .accessibilityIdentifier("tema_sheet_titulo")
                        .padding(.horizontal, DSSpace.lg)
                        .padding(.bottom, DSSpace.sm)
                    ForEach(Array(TemaDoApp.allCases.enumerated()), id: \.element) { indice, tema in
                        if indice > 0 { DivisoriaVoce() }
                        opcao(tema)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, DSSpace.sm)
            }
            .background(Color.ds(DSColor.bgSurface))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: fechar) {
                        Text(verbatim: L10n.tr("voce.tema.sheet.fechar"))
                            .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("tema_sheet_fechar")
                }
            }
        }
    }

    private func opcao(_ tema: TemaDoApp) -> some View {
        let selecionado = tema == temaAtual
        return Button { escolher(tema) } label: {
            HStack(spacing: DSSpace.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: VoceTextos.tema(tema))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    if tema == .auto {
                        Text(verbatim: L10n.tr("voce.tema.auto.subtitulo"))
                            .dsFont(.caption)
                            .foregroundStyle(Color.ds(DSColor.textMuted))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if selecionado {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.ds(DSColor.accent))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: EscolherTemaView.nome(tema)))
        .accessibilityAddTraits(selecionado ? .isSelected : [])
        .accessibilityIdentifier("tema_\(tema.rawValue)")
    }

    /// Nome da opção: "Automático, segue o aparelho", "Claro", "Escuro".
    static func nome(_ tema: TemaDoApp) -> String {
        tema == .auto ? L10n.tr("voce.tema.auto.label") : VoceTextos.tema(tema)
    }
}
