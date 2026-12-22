import Domain
import Foundation
import Observation

/// De onde o `CursorPaginator` tira as páginas: o que está salvo no aparelho e a rede (mesmo nome do Android).
public struct PageSource<Item: Sendable>: Sendable {
    /// Páginas salvas, juntas, com o cursor para continuar (`nil` = nada salvo).
    public var cached: @Sendable () async -> Pagina<Item>?
    /// Uma página da rede (`cursor == nil` = primeira). Lança `AppError` ou `CancellationError`.
    public var fetch: @Sendable (_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item>

    public init(
        cached: @escaping @Sendable () async -> Pagina<Item>? = { nil },
        fetch: @escaping @Sendable (_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item>
    ) {
        self.cached = cached
        self.fetch = fetch
    }
}

extension PageSource where Item == Post {
    /// Posts de uma pessoa pelo repositório (cache em `feed_pagina` + rede).
    public static func posts(de pessoa: Pessoa.ID, repository: any PostsRepository) -> Self {
        PageSource(
            cached: { await repository.postsSalvos(de: pessoa) },
            fetch: { cursor, politica in try await repository.buscarPosts(de: pessoa, cursor: cursor, politica: politica) }
        )
    }
}

/// `Paginator` genérico por cursor (arquitetura §6), igual nos dois apps.
///
/// - `loadFirst()`: mostra o salvo no aparelho e revalida a primeira página (*stale-while-revalidate*).
/// - `loadNextIfNeeded(atual:)`: pede a próxima quando `atual` está a `limiar` itens (ou menos) do fim.
///   Um pedido que chega durante outra carga não dispara nada na hora, mas fica guardado (`pedidosAdiados`),
///   mesmo longe do fim, e é reavaliado contra a lista nova quando essa carga termina: a rede pode trocar as
///   páginas salvas por só a primeira, e a linha que já está na tela não avisa de novo (CT-05).
/// - `refresh()`: primeira página direto da rede (ignora cache HTTP), substituindo a lista.
/// - `retry()`: repete a carga que falhou (primeira página, próxima ou revalidação).
///
/// Estados (`StatusPagina`, D-05): sem nada na tela a primeira carga é `carregandoPrimeira` e a falha é
/// `erro(_, primeiraPagina: true)`; com itens na tela (cache ou refresh), a falha da revalidação vai para
/// `erroRevalidacao` e **não** para o rodapé.
///
/// Garantias: nunca duas cargas ao mesmo tempo (um `refresh` cancela a carga em curso antes de começar a
/// dele), nunca o mesmo cursor duas vezes (trava de página duplicada), nunca o mesmo id duas vezes na lista
/// (dedup, vale o primeiro). Resultado de uma carga que ficou velha (um refresh começou depois) é descartado.
/// Cancelamento volta ao status anterior, sem erro.
///
/// `loadFirst()` mostra todas as páginas salvas e, quando a primeira volta da rede, a lista passa a ser só ela
/// (o cache salvo também recomeça na primeira página): é o mesmo contrato do Android.
@MainActor @Observable
public final class CursorPaginator<Item: Identifiable & Sendable>: Paginator where Item.ID: Sendable {
    public private(set) var state = PageState<Item>()

    @ObservationIgnored private let source: PageSource<Item>
    @ObservationIgnored private let limiar: Int
    @ObservationIgnored private var proximoCursor: String?
    @ObservationIgnored private var cursoresCarregados: Set<String> = []
    @ObservationIgnored private var iniciado = false
    /// Trava: há uma carga em andamento (primeira, próxima ou refresh).
    @ObservationIgnored private var emCarga = false
    /// Itens que apareceram enquanto outra carga segurava a trava (D-06).
    @ObservationIgnored private var pedidosAdiados: Set<Item.ID> = []
    /// Sobe a cada `refresh`/`loadFirst`/`retry` da primeira página: resposta de uma geração antiga é descartada.
    @ObservationIgnored private var geracao = 0
    /// Busca na rede em curso; um `refresh`/`loadFirst`/`retry` da primeira página a cancela.
    @ObservationIgnored private var buscaEmCurso: Task<Pagina<Item>, any Error>?

    /// - Parameter limiar: quantos itens antes do fim já disparam a próxima página.
    public init(source: PageSource<Item>, limiar: Int = 3) {
        self.source = source
        self.limiar = max(0, limiar)
    }

    public func loadFirst() async {
        guard !iniciado else { return }
        iniciado = true
        geracao += 1
        let minhaGeracao = geracao

        if state.itens.isEmpty {
            if let salvo = await source.cached(), !salvo.itens.isEmpty, minhaGeracao == geracao {
                proximoCursor = salvo.proximoCursor
                state.itens = Self.semRepetir(salvo.itens)
                state.doCache = true
                state.status = Self.statusApos(proximoCursor)
            } else if minhaGeracao == geracao {
                state.status = .carregandoPrimeira
            }
        }
        guard minhaGeracao == geracao else { return }
        await carregarPrimeira(politica: .padrao, geracao: minhaGeracao, antes: state.status)
    }

    public func loadNextIfNeeded(atual: Item.ID) async {
        guard !emCarga else {
            pedidosAdiados.insert(atual)   // a carga em andamento reavalia ao terminar
            return
        }
        if precisaDaProxima(atual) { await carregarProxima() }
    }

    public func refresh() async {
        iniciado = true
        geracao += 1
        let minhaGeracao = geracao
        let antes = state.status
        if state.itens.isEmpty {
            state.status = .carregandoPrimeira
        } else {
            state.atualizando = true
            state.erroRevalidacao = nil
        }
        await carregarPrimeira(politica: .ignorarCache, geracao: minhaGeracao, antes: antes)
        if minhaGeracao == geracao { state.atualizando = false }
    }

    public func retry() async {
        switch state.status {
        case .erro(_, primeiraPagina: true):
            geracao += 1
            state.status = .carregandoPrimeira
            await carregarPrimeira(politica: .padrao, geracao: geracao, antes: .ocioso)
        case .erro(_, primeiraPagina: false):
            state.status = .ocioso
            await carregarProxima()
        default:
            // Revalidação que falhou com itens na tela: tenta a primeira página de novo.
            guard state.erroRevalidacao != nil, !emCarga else { return }
            geracao += 1
            state.erroRevalidacao = nil
            await carregarPrimeira(politica: .padrao, geracao: geracao, antes: state.status)
        }
    }

    // MARK: - Cargas

    private func carregarPrimeira(politica: PoliticaRede, geracao minhaGeracao: Int, antes: StatusPagina) async {
        buscaEmCurso?.cancel()   // a carga anterior ficou velha: não deixa duas buscas no ar
        emCarga = true
        do {
            let pagina = try await buscar(nil, politica)
            guard minhaGeracao == geracao else { return }
            state.itens = Self.semRepetir(pagina.itens)
            state.doCache = false
            state.erroRevalidacao = nil
            cursoresCarregados = []
            aplicarFim(pagina.proximoCursor)
        } catch {
            guard minhaGeracao == geracao else { return }
            falhouPrimeira(error, antes: antes)
        }
        emCarga = false
        await atenderPedidosAdiados()
    }

    private func carregarProxima() async {
        guard !emCarga, state.status == .ocioso, let cursor = proximoCursor, !cursoresCarregados.contains(cursor) else { return }
        let minhaGeracao = geracao
        emCarga = true
        state.status = .carregandoMais
        do {
            let pagina = try await buscar(cursor, .padrao)
            guard minhaGeracao == geracao else { return }
            cursoresCarregados.insert(cursor)
            var vistos = Set(state.itens.map(\.id))
            state.itens.append(contentsOf: pagina.itens.filter { vistos.insert($0.id).inserted })
            aplicarFim(pagina.proximoCursor)
        } catch {
            guard minhaGeracao == geracao else { return }
            if let erro = AppError.from(error) {
                state.status = .erro(erro, primeiraPagina: false)
            } else {
                state.status = .ocioso   // cancelado (a tela saiu): sem erro; a próxima aparição pede de novo
            }
        }
        emCarga = false
        await atenderPedidosAdiados()
    }

    /// Ao fim de uma carga: algum item que apareceu durante ela está perto do fim da lista nova?
    private func atenderPedidosAdiados() async {
        let ids = pedidosAdiados
        pedidosAdiados = []
        if ids.contains(where: precisaDaProxima) { await carregarProxima() }
    }

    private func precisaDaProxima(_ id: Item.ID) -> Bool {
        guard state.status == .ocioso, !state.atualizando,
              let cursor = proximoCursor, !cursoresCarregados.contains(cursor),
              let posicao = state.itens.firstIndex(where: { $0.id == id })
        else { return false }
        return posicao >= state.itens.count - 1 - limiar
    }

    /// A busca roda numa `Task` guardada em `buscaEmCurso` (para o refresh poder cancelá-la); o cancelamento
    /// de quem chama também chega nela.
    private func buscar(_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item> {
        let source = source
        let tarefa = Task { try await source.fetch(cursor, politica) }
        buscaEmCurso = tarefa
        defer { if buscaEmCurso == tarefa { buscaEmCurso = nil } }
        return try await withTaskCancellationHandler {
            try await tarefa.value
        } onCancel: {
            tarefa.cancel()
        }
    }

    private func aplicarFim(_ cursor: String?) {
        // Cursor já carregado (servidor em laço) também é fim: nunca pedir a mesma página duas vezes.
        proximoCursor = cursor.flatMap { cursoresCarregados.contains($0) ? nil : $0 }
        state.status = Self.statusApos(proximoCursor)
    }

    private static func statusApos(_ cursor: String?) -> StatusPagina {
        cursor == nil ? .fim : .ocioso
    }

    private func falhouPrimeira(_ error: any Error, antes: StatusPagina) {
        state.atualizando = false
        guard let erro = AppError.from(error) else {
            // Cancelado (a tela saiu): sem erro, volta ao status de antes; a próxima aparição tenta de novo.
            if state.itens.isEmpty {
                state.status = .ocioso
            } else {
                state.status = Self.semCarregando(antes, cursor: proximoCursor)
            }
            if state.itens.isEmpty || state.doCache { iniciado = false }
            return
        }
        if state.itens.isEmpty {
            state.status = .erro(erro, primeiraPagina: true)
        } else {
            // Há itens na tela: aviso discreto, o rodapé continua como estava.
            state.erroRevalidacao = erro
            state.status = Self.semCarregando(antes, cursor: proximoCursor)
        }
    }

    private static func semCarregando(_ status: StatusPagina, cursor: String?) -> StatusPagina {
        switch status {
        case .carregandoPrimeira, .carregandoMais: statusApos(cursor)
        default: status
        }
    }

    private static func semRepetir(_ itens: [Item]) -> [Item] {
        var vistos = Set<Item.ID>()
        return itens.filter { vistos.insert($0.id).inserted }
    }
}
