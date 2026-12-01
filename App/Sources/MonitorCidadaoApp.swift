import DesignSystem
import SwiftUI

@main
struct MonitorCidadaoApp: App {
    /// Raiz de composição, criada uma vez. `let` (e não `@State`): o container não é observável;
    /// quem observa é a `AppNavigation` e cada `Router`.
    private let container: AppContainer
    private let factory: AppFactory

    init() {
        // Fontes do DesignSystem registradas no launch, antes da primeira tela.
        DSFonts.registerIfNeeded()
        let container = AppContainer()
        self.container = container
        factory = AppFactory(container: container)
    }

    var body: some Scene {
        WindowGroup {
            RootView(factory: factory, navigation: container.navigation, ajustes: container.ajustes)
                .environment(\.imageLoader, container.imageLoader)
                .environment(\.a11yAnnouncer, container.announcer)
                // monitorcidadao://perfil/{id} → aba Início com o Perfil empilhado.
                .onOpenURL { container.navigation.open(url: $0) }
                .task { await container.sincronizarAoAbrir() }
                .task { await container.anunciarReversoesDaFila() }
        }
    }
}
