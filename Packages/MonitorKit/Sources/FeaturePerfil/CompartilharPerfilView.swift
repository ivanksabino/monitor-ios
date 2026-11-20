import DesignSystem
import Domain
import Routing
import SwiftUI

/// Sheet "Compartilhar perfil": envia o link `monitorcidadao://perfil/{id}` pelo compartilhamento do sistema.
/// A sheet do sistema prende o foco (a11y-nativo §11); ao fechar, o Perfil devolve o foco ao botão Compartilhar.
public struct CompartilharPerfilView: View {
    public let pessoaID: Pessoa.ID
    private let fechar: () -> Void

    public init(pessoaID: Pessoa.ID, fechar: @escaping () -> Void) {
        self.pessoaID = pessoaID
        self.fechar = fechar
    }

    /// Link do perfil, o mesmo que o deep link do app abre.
    public static func link(_ id: Pessoa.ID) -> URL {
        var components = URLComponents()
        components.scheme = DeepLink.scheme
        components.host = "perfil"
        components.path = "/\(id.rawValue)"
        // Invariável: esquema, host e caminho fixos montam sempre uma URL válida.
        guard let url = components.url else { preconditionFailure("link de perfil inválido para \(id)") }
        return url
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.md) {
                    SectionHeader(L10n.tr("compartilhar.titulo"), level: .h1)
                        .accessibilityIdentifier("compartilhar_titulo")
                    Text(verbatim: L10n.tr("compartilhar.descricao"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                    ShareLink(item: Self.link(pessoaID)) {
                        Label {
                            Text(verbatim: L10n.tr("compartilhar.enviar"))
                        } icon: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DSButtonStyle(.primary))
                    .accessibilityIdentifier("compartilhar_enviar")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DSSpace.lg)
            }
            .background(Color.ds(DSColor.bgSurface))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // Alvo mínimo de 44 × 44 pt (B8): o texto sozinho na barra fica menor que isso.
                    Button(action: fechar) {
                        Text(verbatim: L10n.tr("compartilhar.fechar"))
                            .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                            .contentShape(Rectangle())
                    }
                        .accessibilityIdentifier("compartilhar_fechar")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
