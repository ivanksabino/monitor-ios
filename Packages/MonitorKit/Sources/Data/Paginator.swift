import Domain
import Foundation
import Observation

/// De onde o `Paginator` lê: o que está salvo no aparelho e a rede.
public struct FontePaginada<Item: Sendable>: Sendable {
    /// Páginas salvas, juntas (`nil` = nada salvo).
    public var salvo: @Sendable () async -> Pagina<Item>?
    /// Uma página da rede (`cursor == nil` = primeira). Lança `AppError` ou `CancellationError`.
    public var buscar: @Sendable (_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item>

    public init(
        salvo: @escaping @Sendable () async -> Pagina<Item>? = { nil },
        buscar: @escaping @Sendable (_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item>
    ) {
        self.salvo = salvo
        self.buscar = buscar
    }
}

extension FontePaginada where Item == Post {
    /// Posts de uma pessoa pelo repositório (cache em `feed_pagina` + rede).
    public static func posts(de pessoa: Pessoa.ID, repository: any PostsRepository) -> Self {
        FontePaginada(
            salvo: { await repository.postsSalvos(de: pessoa) },
            buscar: { cursor, politica in try await repository.buscarPosts(de: pessoa, cursor: cursor, politica: politica) }
        )
    }
}

/// Lista paginada por cursor, genérica (mesmo contrato no Android).
///
/// - `loadFirst()`: mostra o salvo no aparelho e revalida a primeira página (*stale-while-revalidate*).
/// - `loadNextIfNeeded(atual:)`: pede a próxima quando `atual` está a `limiar` itens (ou menos) do fim.
/// - `refresh()`: primeira página direto da rede (ignora cache HTTP), substituindo a lista.
/// - `retry()`: repete a operação que falhou (primeira, próxima ou refresh).
///
/// Garantias: nunca duas cargas ao mesmo tempo (a próxima página espera a trava; um `refresh` cancela a
/// carga em curso antes de começar a dele), nunca o mesmo cursor duas vezes (trava de página duplicada),
/// nunca o mesmo id duas vezes na lista (dedup, vale o primeiro). Resultado de uma carga que ficou velha
/// (um refresh começou depois) é descartado. Cancelamento volta ao status anterior, sem erro.
///
/// `loadFirst()` mostra todas as páginas salvas e, quando a primeira volta da rede, a lista passa a ser só ela
/// (o cache salvo também recomeça na primeira página): é o mesmo contrato do Android.
@MainActor @Observable
public final class Paginator<Item: Identifiable & Sendable>: ListaPaginada where Item.ID: Sendable {
    public private(set) var state = PageState<Item>()

    @ObservationIgnored private let fonte: FontePaginada<Item>
    @ObservationIgnored private let limiar: Int
    @ObservationIgnored private var proximoCursor: String?
    @ObservationIgnored private var cursoresCarregados: Set<String> = []
    @ObservationIgnored private var iniciado = false
    /// Sobe a cada `refresh`/`loadFirst`: resposta de uma geração antiga é descartada.
    @ObservationIgnored private var geracao = 0
    @ObservationIgnored private var operacaoQueFalhou: Operacao?
    /// Busca na rede em curso; um `refresh`/`loadFirst`/`retry` da primeira página a cancela.
    @ObservationIgnored private var buscaEmCurso: Task<Pagina<Item>, any Error>?

    private enum Operacao {
        case primeira
        case proxima
        case refresh
    }

    /// - Parameter limiar: quantos itens antes do fim já disparam a próxima página.
    public init(fonte: FontePaginada<Item>, limiar: Int = 3) {
        self.fonte = fonte
        self.limiar = max(0, limiar)
    }

    public func loadFirst() async {
        guard !iniciado else { return }
        iniciado = true
        geracao += 1
        let minhaGeracao = geracao
        let antes = state.status
        state.status = .carregando

        if let salvo = await fonte.salvo(), !salvo.itens.isEmpty, minhaGeracao == geracao {
            state.itens = Self.semRepetir(salvo.itens)
            state.deCache = true
        }
        await carregarPrimeira(politica: .padrao, geracao: minhaGeracao, operacao: .primeira, antes: antes)
    }

    public func loadNextIfNeeded(atual: Item.ID) async {
        guard let posicao = state.itens.firstIndex(where: { $0.id == atual }),
              posicao >= state.itens.count - 1 - limiar
        else { return }
        await carregarProxima()
    }

    public func refresh() async {
        iniciado = true
        geracao += 1
        let minhaGeracao = geracao
        let antes = state.status
        state.status = .carregando
        state.atualizando = true
        await carregarPrimeira(politica: .ignorarCache, geracao: minhaGeracao, operacao: .refresh, antes: antes)
        if minhaGeracao == geracao { state.atualizando = false }
    }

    public func retry() async {
        guard case .erro = state.status, let operacao = operacaoQueFalhou else { return }
        switch operacao {
        case .primeira:
            geracao += 1
            let antes = state.status
            state.status = .carregando
            await carregarPrimeira(politica: .padrao, geracao: geracao, operacao: .primeira, antes: antes)
        case .proxima:
            state.status = .ocioso
            await carregarProxima()
        case .refresh:
            await refresh()
        }
    }

    // MARK: - Cargas

    private func carregarPrimeira(politica: PoliticaRede, geracao minhaGeracao: Int, operacao: Operacao, antes: PageState<Item>.Status) async {
        buscaEmCurso?.cancel()   // a carga anterior ficou velha: não deixa duas buscas no ar
        do {
            let pagina = try await buscar(nil, politica)
            guard minhaGeracao == geracao else { return }
            state.itens = Self.semRepetir(pagina.itens)
            state.deCache = false
            cursoresCarregados = []
            aplicarFim(pagina.proximoCursor)
        } catch {
            guard minhaGeracao == geracao else { return }
            falhou(error, operacao: operacao, antes: antes)
        }
    }

    private func carregarProxima() async {
        guard state.status == .ocioso, let cursor = proximoCursor, !cursoresCarregados.contains(cursor) else { return }
        let minhaGeracao = geracao
        state.status = .carregando   // trava: nenhuma outra carga começa até esta terminar
        do {
            let pagina = try await buscar(cursor, .padrao)
            guard minhaGeracao == geracao else { return }
            cursoresCarregados.insert(cursor)
            var vistos = Set(state.itens.map(\.id))
            state.itens.append(contentsOf: pagina.itens.filter { vistos.insert($0.id).inserted })
            aplicarFim(pagina.proximoCursor)
        } catch {
            guard minhaGeracao == geracao else { return }
            falhou(error, operacao: .proxima, antes: .ocioso)
        }
    }

    /// A busca roda numa `Task` guardada em `buscaEmCurso` (para o refresh poder cancelá-la); o cancelamento
    /// de quem chama também chega nela.
    private func buscar(_ cursor: String?, _ politica: PoliticaRede) async throws -> Pagina<Item> {
        let fonte = fonte
        let tarefa = Task { try await fonte.buscar(cursor, politica) }
        buscaEmCurso = tarefa
        defer { if buscaEmCurso == tarefa { buscaEmCurso = nil } }
        return try await withTaskCancellationHandler {
            try await tarefa.value
        } onCancel: {
            tarefa.cancel()
        }
    }

    private func aplicarFim(_ cursor: String?) {
        proximoCursor = cursor
        operacaoQueFalhou = nil
        // Cursor já carregado (servidor em laço) também é fim: nunca pedir a mesma página duas vezes.
        if let cursor, !cursoresCarregados.contains(cursor) {
            state.status = .ocioso
        } else {
            state.status = .fim
        }
    }

    private func falhou(_ error: any Error, operacao: Operacao, antes: PageState<Item>.Status) {
        guard let erro = AppError.from(error) else {
            // Cancelado (a tela saiu): sem erro, volta ao status de antes; a próxima aparição tenta de novo.
            state.status = antes == .carregando ? .ocioso : antes
            if operacao != .proxima, state.itens.isEmpty || state.deCache { iniciado = false }
            return
        }
        operacaoQueFalhou = operacao
        state.status = .erro(erro)
    }

    private static func semRepetir(_ itens: [Item]) -> [Item] {
        var vistos = Set<Item.ID>()
        return itens.filter { vistos.insert($0.id).inserted }
    }
}
