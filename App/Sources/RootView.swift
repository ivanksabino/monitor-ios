import Routing
import SwiftUI

/// Casca do app: barra de abas nativa com as 5 abas, cada uma com o seu `Router` e a sua pilha.
///
/// Acessibilidade: a `TabView` do sistema já entrega o contrato de barra de abas (item selecionado,
/// posição "1 de 5"); o rótulo fica sempre visível e o ícone é decorativo (o nome vem do texto).
///
/// Tema (aba Você, D-37): `preferredColorScheme` na raiz com o tema salvo; `nil` (automático) segue o aparelho, claro e
/// escuro vencem o aparelho no app todo (sheets inclusive) e mudam na hora.
struct RootView: View {
    let factory: AppFactory
    let navigation: AppNavigation
    let ajustes: AjustesNasPreferencias

    var body: some View {
        TabView(selection: Binding(get: { navigation.selectedTab }, set: { navigation.select($0) })) {
            ForEach(Routing.Tab.allCases) { tab in
                SwiftUI.Tab(value: tab) {
                    AbaView(tab: tab, factory: factory, router: navigation.router(for: tab))
                } label: {
                    Label(tab.titulo, systemImage: tab.icone)
                }
            }
        }
        .preferredColorScheme(ajustes.colorScheme)
    }
}

/// Uma aba: `NavigationStack` ligado ao `Router` dela, destinos e sheets montados pelo `AppFactory`.
struct AbaView: View {
    let tab: Routing.Tab
    let factory: AppFactory
    @Bindable var router: Router

    var body: some View {
        NavigationStack(path: $router.path) {
            factory.makeRaiz(tab, router: router)
                .navigationDestination(for: Route.self) { route in
                    // Identidade por rota: com a mesma profundidade (deep link de Perfil sobre Perfil), o
                    // NavigationStack reaproveitaria a view e o @State do ViewModel da pessoa anterior.
                    factory.make(route, router: router)
                        .id(route)
                }
        }
        // `tab_<nome>` no botão da barra (o modificador no `Tab` não chega à UITabBar).
        .background(IdentificadoresDaTabBar())
        .sheet(item: $router.sheet) { sheet in
            factory.make(sheet, router: router)
        }
    }
}

extension Routing.Tab {
    /// Rótulo visível da aba (String Catalog do app).
    var titulo: String {
        switch self {
        case .inicio: String(localized: "aba.inicio")
        case .explorar: String(localized: "aba.explorar")
        case .entenda: String(localized: "aba.entenda")
        case .participe: String(localized: "aba.participe")
        case .voce: String(localized: "aba.voce")
        }
    }

    /// SF Symbol equivalente ao ícone do protótipo.
    var icone: String {
        switch self {
        case .inicio: "house"
        case .explorar: "magnifyingglass"
        case .entenda: "book"
        case .participe: "checkmark.rectangle.portrait"
        case .voce: "person"
        }
    }
}
