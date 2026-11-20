import SwiftUI

/// Tela que ainda não existe: título da tela (h1) + "Em construção".
/// Sem foco forçado no título (a11y-nativo §1); o texto escala e reflui com Dynamic Type.
public struct EmConstrucaoView: View {
    private let titulo: String
    private let testID: String

    /// - Parameter testID: identificador do título (ex.: `explorar_titulo`).
    public init(titulo: String, testID: String) {
        self.titulo = titulo
        self.testID = testID
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SectionHeader(titulo, level: .h1)
                    .accessibilityIdentifier(testID)
                Text(verbatim: Self.mensagem)
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DSSpace.lg)
        }
        .background(Color.ds(DSColor.bgCanvas))
    }

    /// "Em construção".
    public static var mensagem: String { L10n.tr("em_construcao.mensagem") }
}

#Preview("Em construção") {
    EmConstrucaoView(titulo: "Explorar", testID: "explorar_titulo")
}
