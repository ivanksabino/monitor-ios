import DesignSystem
import Domain
import SwiftUI

/// Sheet placeholder "Alertas — em breve". A sheet do sistema já prende o foco (a11y-nativo §11);
/// ao fechar, o Perfil devolve o foco ao botão Alertas.
public struct AlertasView: View {
    public let pessoaID: Pessoa.ID
    private let fechar: () -> Void

    public init(pessoaID: Pessoa.ID, fechar: @escaping () -> Void) {
        self.pessoaID = pessoaID
        self.fechar = fechar
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.md) {
                    SectionHeader(L10n.tr("alertas.titulo"), level: .h1)
                        .accessibilityIdentifier("alertas_titulo")
                    Text(verbatim: L10n.tr("alertas.descricao"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DSSpace.lg)
            }
            .background(Color.ds(DSColor.bgSurface))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: fechar) { Text(verbatim: L10n.tr("alertas.fechar")) }
                        .accessibilityIdentifier("alertas_fechar")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
