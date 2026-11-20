import SwiftUI

/// Uma aba de `SegmentedTabs` ou `SectionTabs`.
public struct TabOption<ID: Hashable & Sendable>: Identifiable, Sendable {
    public let id: ID
    /// Nome visível e acessível (o mesmo, WCAG 2.5.3).
    public let title: String
    /// `accessibilityIdentifier` estável (ex.: `perfil_segmento_resumo`), separado do nome.
    public let testID: String

    public init(id: ID, title: String, testID: String) {
        self.id = id
        self.title = title
        self.testID = testID
    }
}

/// Regra de troca de aba (a11y-nativo §5): **idempotente**. Tocar na aba já selecionada não muda nada
/// (não recarrega, não anuncia).
public enum TabSelection {
    /// Nova seleção, ou `nil` se o toque não muda nada.
    public static func change<ID: Equatable>(from current: ID, to tapped: ID) -> ID? {
        current == tapped ? nil : tapped
    }
}

/// Contrato de abas aplicado a um item (a11y-nativo §5): botão + `.isSelected` só no selecionado,
/// nome localizado, identificador estável. A posição "1 de 2" vem do contêiner com `.isTabBar`.
struct TabOptionAccessibility: ViewModifier {
    let isSelected: Bool
    let testID: String

    func body(content: Content) -> some View {
        content
            .accessibilityAddTraits(Self.traits(isSelected: isSelected))
            .accessibilityIdentifier(testID)
    }

    static func traits(isSelected: Bool) -> AccessibilityTraits {
        isSelected ? [.isButton, .isSelected] : .isButton
    }
}

/// Contrato de abas aplicado ao contêiner: agrupa os itens (`.contain`), com nome de grupo e
/// comportamento de barra de abas (`.isTabBar`), sem engolir os itens.
private struct TabGroupAccessibility: ViewModifier {
    let label: String

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isTabBar)
            .accessibilityLabel(Text(verbatim: label))
    }
}

// MARK: - Segmentado

/// Controle segmentado ("Resumo | Em números"). Trilho `segment/track`, segmento ativo em `bg/surface`.
/// Altura mínima 44 pt; o texto quebra linha em Dynamic Type grande.
public struct SegmentedTabs<ID: Hashable & Sendable>: View {
    private let items: [TabOption<ID>]
    @Binding private var selection: ID
    private let accessibilityLabel: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter accessibilityLabel: nome do grupo ("Forma de ver o mandato").
    public init(_ items: [TabOption<ID>], selection: Binding<ID>, accessibilityLabel: String) {
        self.items = items
        _selection = selection
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        HStack(spacing: DSSpace.xs) {
            ForEach(items) { item in
                let isSelected = item.id == selection
                Button {
                    select(item.id)
                } label: {
                    Text(verbatim: item.title)
                        .dsFont(.tab)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color.ds(isSelected ? DSColor.textInk : DSColor.textMuted))
                        .padding(.horizontal, DSSpace.sm)
                        .padding(.vertical, DSSpace.xs)
                        .frame(maxWidth: .infinity, minHeight: DSTouch.minimum)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: DSRadius.sm, style: .continuous)
                                    .fill(Color.ds(DSColor.bgSurface))
                                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: DSRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .modifier(TabOptionAccessibility(isSelected: isSelected, testID: item.testID))
            }
        }
        .padding(DSSpace.xs)
        .background(Color.ds(DSColor.segmentTrack), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .modifier(TabGroupAccessibility(label: accessibilityLabel))
    }

    private func select(_ id: ID) {
        guard let next = TabSelection.change(from: selection, to: id) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { selection = next }
    }
}

// MARK: - Seções roláveis

/// Abas de seção em chips roláveis na horizontal (Posts, Sobre, Atuação...). Mesmo contrato de abas do
/// segmentado; alvo de 44 pt (o protótipo tinha 36). A aba selecionada rola para ficar visível.
public struct SectionTabs<ID: Hashable & Sendable>: View {
    private let items: [TabOption<ID>]
    @Binding private var selection: ID
    private let accessibilityLabel: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter accessibilityLabel: nome do grupo ("Seções do perfil").
    public init(_ items: [TabOption<ID>], selection: Binding<ID>, accessibilityLabel: String) {
        self.items = items
        _selection = selection
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DSSpace.xs) {
                    ForEach(items) { item in
                        chip(item)
                            .id(item.id)
                    }
                }
            }
            .modifier(TabGroupAccessibility(label: accessibilityLabel))
            .onAppear {
                // Seleção inicial fora da área visível (deep link, estado restaurado): começa à vista, sem animar.
                proxy.scrollTo(selection, anchor: .center)
            }
            .onChange(of: selection) { _, new in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(new, anchor: .center)
                }
            }
        }
    }

    private func chip(_ item: TabOption<ID>) -> some View {
        let isSelected = item.id == selection
        return Button {
            if let next = TabSelection.change(from: selection, to: item.id) { selection = next }
        } label: {
            Text(verbatim: item.title)
                .dsFont(.sectionTab)
                .foregroundStyle(Color.ds(isSelected ? DSColor.bgSurface : DSColor.textBody))
                .padding(.horizontal, 14)
                .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                .background(
                    Capsule().fill(isSelected ? Color.ds(DSColor.textInk) : Color.clear)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(TabOptionAccessibility(isSelected: isSelected, testID: item.testID))
    }
}

#Preview("Abas") {
    struct Demo: View {
        enum Vista: Hashable, Sendable { case resumo, numeros }
        enum Secao: String, Hashable, Sendable, CaseIterable { case posts, sobre, atuacao, dinheiro, votos, imprensa }
        @State var vista = Vista.resumo
        @State var secao = Secao.posts
        var body: some View {
            VStack(spacing: DSSpace.lg) {
                SegmentedTabs(
                    [TabOption(id: Vista.resumo, title: "Resumo", testID: "perfil_segmento_resumo"),
                     TabOption(id: Vista.numeros, title: "Em números", testID: "perfil_segmento_numeros")],
                    selection: $vista,
                    accessibilityLabel: "Forma de ver o mandato"
                )
                SectionTabs(
                    Secao.allCases.map { TabOption(id: $0, title: $0.rawValue.capitalized, testID: "perfil_secao_\($0.rawValue)") },
                    selection: $secao,
                    accessibilityLabel: "Seções do perfil"
                )
            }
            .padding()
            .background(Color.ds(DSColor.bgCanvas))
        }
    }
    return Demo()
}
