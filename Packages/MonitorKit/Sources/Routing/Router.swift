import Observation

/// Pilha de navegação e sheet de **uma** aba. Cada aba tem o seu.
///
/// A pilha é guardada como `[Route]` (e não `NavigationPath`) para ser inspecionável em teste
/// e para o deep link montar a pilha inteira de uma vez; o `NavigationStack` aceita os dois.
@MainActor @Observable
public final class Router {
    public var path: [Route]
    public var sheet: Sheet?

    public init(path: [Route] = [], sheet: Sheet? = nil) {
        self.path = path
        self.sheet = sheet
    }

    /// Empilha `route`. Toque duplo rápido não empilha a mesma rota duas vezes: a rota igual à do topo é
    /// ignorada (mesmo comportamento do Android, D-10).
    public func push(_ route: Route) {
        guard path.last != route else { return }
        path.append(route)
    }

    public func pop() {
        if !path.isEmpty { path.removeLast() }
    }

    public func popToRoot() {
        path.removeAll()
    }

    /// Substitui a pilha (deep link). Mesmo nome do Android.
    public func reset(_ routes: [Route]) {
        path = routes
    }

    public func present(_ sheet: Sheet) {
        self.sheet = sheet
    }

    public func dismissSheet() {
        sheet = nil
    }
}
