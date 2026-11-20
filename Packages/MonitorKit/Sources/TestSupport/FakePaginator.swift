import Domain
import Observation

/// `Paginator` em memória para testes de feature (a feature não conhece o `CursorPaginator` do Data).
///
/// Cumpre o contrato que a tela usa: primeira carga idempotente, próxima página só perto do fim e com a
/// lista ociosa, `fim` depois da última página, `retry()` repetindo exatamente a página que falhou e
/// `refresh()` recomeçando da primeira. `falharUmaVez(pagina:com:)` injeta o erro de uma página.
@MainActor @Observable
public final class FakePaginator<Item: Identifiable & Sendable>: Paginator where Item.ID: Sendable {
    public private(set) var state = PageState<Item>()

    @ObservationIgnored private let paginas: [[Item]]
    @ObservationIgnored private let limiar: Int
    @ObservationIgnored private var proxima = 0
    @ObservationIgnored private var falhas: [Int: AppError] = [:]
    @ObservationIgnored private var paginaQueFalhou: Int?
    /// Índices das páginas pedidas, em ordem (inclui as que falharam).
    @ObservationIgnored public private(set) var pedidos: [Int] = []

    /// - Parameters:
    ///   - paginas: conteúdo de cada página, em ordem.
    ///   - limiar: quantos itens antes do fim já disparam a próxima página.
    public init(paginas: [[Item]], limiar: Int = 1) {
        self.paginas = paginas
        self.limiar = limiar
    }

    /// A próxima carga da página `pagina` (0 = primeira) falha com `erro`.
    public func falharUmaVez(pagina: Int, com erro: AppError) {
        falhas[pagina] = erro
    }

    public func loadFirst() async {
        guard pedidos.isEmpty else { return }
        await carregar(0)
    }

    public func loadNextIfNeeded(atual: Item.ID) async {
        guard state.status == .ocioso, let indice = state.itens.firstIndex(where: { $0.id == atual }),
              indice >= state.itens.count - 1 - limiar else { return }
        await carregar(proxima)
    }

    public func refresh() async {
        state.atualizando = true
        await carregar(0)
        state.atualizando = false
    }

    public func retry() async {
        guard let pagina = paginaQueFalhou else { return }
        await carregar(pagina)
    }

    private func carregar(_ pagina: Int) async {
        guard paginas.indices.contains(pagina) else {
            state.status = .fim
            return
        }
        pedidos.append(pagina)
        let primeira = pagina == 0
        if primeira, state.itens.isEmpty {
            state.status = .carregandoPrimeira
        } else if !primeira {
            state.status = .carregandoMais
        }
        await Task.yield()
        if let erro = falhas.removeValue(forKey: pagina) {
            if primeira, !state.itens.isEmpty {
                // Com itens na tela, a falha da primeira página é de revalidação: não vai para o rodapé.
                state.erroRevalidacao = erro
                paginaQueFalhou = pagina
                return
            }
            paginaQueFalhou = pagina
            state.status = .erro(erro, primeiraPagina: primeira)
            return
        }
        state.erroRevalidacao = nil
        paginaQueFalhou = nil
        state.itens = pagina == 0 ? paginas[0] : state.itens + paginas[pagina]
        proxima = pagina + 1
        state.status = proxima < paginas.count ? .ocioso : .fim
    }
}
