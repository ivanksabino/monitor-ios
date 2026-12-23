#if DEBUG
import SwiftUI

/// Catálogo dos componentes para preview (claro, escuro e fonte grande). Conteúdo fictício.
struct CatalogoDesignSystem: View {
    @State private var seguindo = false
    @State private var vista = "resumo"
    @State private var secao = "posts"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.lg) {
                SectionHeader("Ana Ribeiro", level: .h1)
                Text(verbatim: "Deputada federal · PEX · Paraíba")
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                StatusChipsGroup([
                    ChipModel("Em exercício", tone: .accent),
                    ChipModel("Mandato 2027–2031"),
                    ChipModel("1º mandato"),
                ])
                AdaptiveStack {
                    ToggleButton(.seguir(nome: "Ana Ribeiro"), isOn: seguindo) { seguindo.toggle() }
                    SecondaryButton("Alertas", systemImage: "bell") {}
                }
                SegmentedTabs(
                    [TabOption(id: "resumo", title: "Resumo", testID: "perfil_segmento_resumo"),
                     TabOption(id: "numeros", title: "Em números", testID: "perfil_segmento_numeros")],
                    selection: $vista,
                    accessibilityLabel: "Forma de ver o mandato"
                )
                SectionHeader("Resumo do mandato em 2027", level: .h2, style: .overline)
                AdaptiveGrid {
                    StatCard(value: "92%", caption: "de presença")
                    StatCard(value: "14", caption: "projetos apresentados")
                    StatCard(value: FormatoDinheiro.compacto(centavos: 11_234_018), caption: "da cota em 2027")
                    StatCard(value: FormatoDinheiro.compacto(centavos: 840_000_000), caption: "em emendas empenhadas")
                }
                DataCard {
                    PresenceGrid((1...20).map { $0 != 6 && $0 != 15 }, titulo: "Presença · últimos 20 dias com sessão")
                    DataRow(key: "votou_com_partido", value: "94%", accessibilityLabel: "Votou com o partido em 94% das votações")
                }
                SectionTabs(
                    ["posts", "sobre", "atuacao", "dinheiro"].map { TabOption(id: $0, title: $0.capitalized, testID: "perfil_secao_\($0)") },
                    selection: $secao,
                    accessibilityLabel: "Seções do perfil"
                )
                PostCard(PostCardPreviewData.votou)
                PostCard(PostCardPreviewData.generico)
                ListFooter(.erro) {}
                RemoteImage(url: nil).frame(width: 96, height: 96).clipShape(Circle())
            }
            .padding(DSSpace.md)
        }
        .background(Color.ds(DSColor.bgCanvas))
    }
}

#Preview("Catálogo — claro") {
    CatalogoDesignSystem()
}

#Preview("Catálogo — escuro") {
    CatalogoDesignSystem()
        .preferredColorScheme(.dark)
}

#Preview("Catálogo — fonte grande (AX3)") {
    CatalogoDesignSystem()
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
