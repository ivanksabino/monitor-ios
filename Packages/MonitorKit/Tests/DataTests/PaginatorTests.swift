import Data
import Domain
import Foundation
import Synchronization
import Testing

/// Fonte paginada controlada pelo teste: páginas por cursor, falhas programadas por cursor e,
/// opcionalmente, um portão que segura as respostas até o teste abrir.
actor FonteDeTeste {
    private let paginas: [String: PaginaPosts]   // "" = primeira página
    private var falhas: [String: [AppError]]
    private(set) var pedidos: [(cursor: String?, politica: PoliticaRede)] = []
    private var segurando = false
    private var esperando: [CheckedContinuation<Void, Never>] = []

    init(paginas: [String: PaginaPosts], falhas: [String: [AppError]] = [:]) {
        self.paginas = paginas
        self.falhas = falhas
    }

    func segurar() { segurando = true }

    func soltar() {
        segurando = false
        esperando.forEach { $0.resume() }
        esperando = []
    }

    var emEspera: Int { esperando.count }

    func buscar(_ cursor: String?, _ politica: PoliticaRede) async throws -> PaginaPosts {
        pedidos.append((cursor, politica))
        if segurando { await withCheckedContinuation { esperando.append($0) } }
        let chave = cursor ?? ""
        if var lista = falhas[chave], !lista.isEmpty {
            let erro = lista.removeFirst()
            falhas[chave] = lista
            throw erro
        }
        guard let pagina = paginas[chave] else { throw AppError.naoEncontrado }
        return pagina
    }

    nonisolated func fonte(salvo: PaginaPosts? = nil) -> PageSource<Post> {
        PageSource(cached: { salvo }, fetch: { try await self.buscar($0, $1) })
    }

    func esperarPedidosEmEspera(_ n: Int) async {
        while esperando.count < n { await Task.yield() }
    }
}

@MainActor
@Suite("CursorPaginator<Item>")
struct PaginatorTests {
    private let p1: PaginaPosts
    private let p2: PaginaPosts
    private let p3: PaginaPosts

    init() throws {
        p1 = try Fixture.pagina("cam-1001", 1)
        p2 = try Fixture.pagina("cam-1001", 2)
        p3 = try Fixture.pagina("cam-1001", 3)
    }

    private var paginas: [String: PaginaPosts] { ["": p1, "p2": p2, "p3": p3] }

    @Test("Até o fim com erro e retry no meio")
    func ateOFimComErroERetry() async {
        let fonte = FonteDeTeste(paginas: paginas, falhas: ["p2": [.semConexao]])
        let paginator = CursorPaginator(source: fonte.fonte(), limiar: 1)

        await paginator.loadFirst()
        #expect(paginator.state.itens.count == 4)
        #expect(paginator.state.status == .ocioso)

        // Longe do fim: não pede.
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[0].id)
        #expect(await fonte.pedidos.count == 1)

        // Perto do fim: pede p2, que falha.
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[2].id)
        #expect(paginator.state.status == .erro(.semConexao, primeiraPagina: false))
        #expect(paginator.state.erro == .semConexao)
        #expect(paginator.state.itens.count == 4)

        // Em erro, rolar não dispara de novo sozinho: só o "Tentar de novo".
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        #expect(await fonte.pedidos.count == 2)

        await paginator.retry()
        #expect(paginator.state.itens.count == 8)
        #expect(paginator.state.status == .ocioso)

        await paginator.loadNextIfNeeded(atual: paginator.state.itens[7].id)
        #expect(paginator.state.itens.count == 12)
        #expect(paginator.state.status == .fim)
        #expect(paginator.state.fim)

        // No fim, nada mais é pedido.
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[11].id)
        await paginator.retry()
        #expect(await fonte.pedidos.map(\.cursor) == [nil, "p2", "p2", "p3"])
        #expect(paginator.state.itens.map(\.id.rawValue) == (1...12).map { String(format: "post-cam-1001-%02d", $0) })
    }

    @Test("Erro na primeira página e retry")
    func erroNaPrimeira() async {
        let fonte = FonteDeTeste(paginas: paginas, falhas: ["": [.servidorIndisponivel]])
        let paginator = CursorPaginator(source: fonte.fonte())

        await paginator.loadFirst()
        #expect(paginator.state.itens.isEmpty)
        #expect(paginator.state.status == .erro(.servidorIndisponivel, primeiraPagina: true))

        await paginator.loadFirst()   // idempotente: não repete sozinho
        #expect(await fonte.pedidos.count == 1)

        await paginator.retry()
        #expect(paginator.state.itens.count == 4)
        #expect(paginator.state.status == .ocioso)
    }

    @Test("Trava: duas chamadas ao mesmo tempo pedem a página uma vez só")
    func travaDePaginaDuplicada() async {
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte(), limiar: 2)
        await paginator.loadFirst()

        await fonte.segurar()
        let ultimo = paginator.state.itens[3].id
        let primeira = Task { await paginator.loadNextIfNeeded(atual: ultimo) }
        await fonte.esperarPedidosEmEspera(1)
        #expect(paginator.state.status == .carregandoMais)
        await paginator.loadNextIfNeeded(atual: ultimo)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[2].id)
        await fonte.soltar()
        await primeira.value

        #expect(await fonte.pedidos.map(\.cursor) == [nil, "p2"])
        #expect(paginator.state.itens.count == 8)
    }

    @Test("Dedup por id: item repetido na página seguinte não entra de novo")
    func dedupPorID() async {
        let repetida = PaginaPosts(itens: [p1.itens[3]] + p2.itens, proximoCursor: nil)
        let fonte = FonteDeTeste(paginas: ["": p1, "p2": repetida])
        let paginator = CursorPaginator(source: fonte.fonte())

        await paginator.loadFirst()
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        #expect(paginator.state.itens.count == 8)
        #expect(Set(paginator.state.itens.map(\.id)).count == 8)
        #expect(paginator.state.status == .fim)
    }

    @Test("Servidor em laço (cursor repetido) termina a lista em vez de pedir a mesma página")
    func cursorRepetido() async {
        let laco = PaginaPosts(itens: p2.itens, proximoCursor: "p2")
        let fonte = FonteDeTeste(paginas: ["": p1, "p2": laco])
        let paginator = CursorPaginator(source: fonte.fonte())

        await paginator.loadFirst()
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[7].id)
        #expect(paginator.state.status == .fim)
        #expect(await fonte.pedidos.map(\.cursor) == [nil, "p2"])
    }

    @Test("Stale-while-revalidate: mostra o salvo e troca pela primeira página da rede")
    func salvoDepoisRede() async {
        let salvo = PaginaPosts(itens: Array(p1.itens.prefix(2)) + p2.itens, proximoCursor: "p3")
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte(salvo: salvo))

        await fonte.segurar()
        let carga = Task { await paginator.loadFirst() }
        await fonte.esperarPedidosEmEspera(1)
        #expect(paginator.state.itens.count == 6)
        #expect(paginator.state.doCache)
        // Com o salvo na tela, o rodapé não fica em "carregando": a revalidação é silenciosa.
        #expect(paginator.state.status == .ocioso)

        await fonte.soltar()
        await carga.value
        #expect(paginator.state.itens == p1.itens)
        #expect(!paginator.state.doCache)
        #expect(paginator.state.status == .ocioso)
    }

    @Test("Rede fora com salvo: mantém o salvo e o erro vai para erroRevalidacao, não para o rodapé (D-05)")
    func salvoComErro() async {
        let fonte = FonteDeTeste(paginas: paginas, falhas: ["": [.semConexao]])
        let paginator = CursorPaginator(source: fonte.fonte(salvo: p1))
        await paginator.loadFirst()
        #expect(paginator.state.itens == p1.itens)
        #expect(paginator.state.doCache)
        #expect(paginator.state.erroRevalidacao == .semConexao)
        #expect(paginator.state.erro == nil)
        #expect(paginator.state.status == .ocioso)

        await paginator.retry()   // repete a revalidação
        #expect(paginator.state.itens == p1.itens)
        #expect(!paginator.state.doCache)
        #expect(paginator.state.erroRevalidacao == nil)
    }

    @Test("Primeira carga sem salvo: carregandoPrimeira enquanto a rede responde (D-05)")
    func carregandoPrimeira() async {
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte())
        await fonte.segurar()
        let carga = Task { await paginator.loadFirst() }
        await fonte.esperarPedidosEmEspera(1)
        #expect(paginator.state.status == .carregandoPrimeira)
        await fonte.soltar()
        await carga.value
        #expect(paginator.state.status == .ocioso)
    }

    @Test("Erro no refresh com itens na tela vai para erroRevalidacao; o rodapé continua como estava (D-05)")
    func erroNoRefresh() async {
        let fonte = FonteDeTeste(paginas: paginas)
        let falhando = FonteDeTeste(paginas: paginas, falhas: ["": [.semConexao]])
        let outro = CursorPaginator(source: PageSource(fetch: { cursor, politica in
            if politica == .ignorarCache { return try await falhando.buscar(cursor, politica) }
            return try await fonte.buscar(cursor, politica)
        }))
        await outro.loadFirst()
        #expect(outro.state.itens == p1.itens)
        await outro.refresh()
        #expect(outro.state.itens == p1.itens)
        #expect(outro.state.status == .ocioso)
        #expect(outro.state.erroRevalidacao == .semConexao)
        #expect(!outro.state.atualizando)
    }

    @Test("Pedido de página durante a revalidação fica guardado e é reavaliado ao fim dela (D-06)")
    func pedidoAdiado() async {
        // Salvo: p1 + p2 (cursor p3). A rede devolve p1 com 2 itens só, então o último item do salvo
        // não está mais na lista nova: o pedido guardado é reavaliado e descartado.
        let salvo = PaginaPosts(itens: p1.itens + p2.itens, proximoCursor: "p3")
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte(salvo: salvo), limiar: 1)

        await fonte.segurar()
        let carga = Task { await paginator.loadFirst() }
        await fonte.esperarPedidosEmEspera(1)
        // Chegou ao fim da lista do salvo enquanto a primeira página ainda vinha da rede: nada sai agora.
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[7].id)
        #expect(await fonte.pedidos.map(\.cursor) == [nil])
        await fonte.soltar()
        await carga.value
        // A lista nova é p1 (4 itens); o item que pediu não está nela: nada a pedir.
        #expect(paginator.state.itens == p1.itens)
        #expect(await fonte.pedidos.map(\.cursor) == [nil])
    }

    @Test("Pedido adiado de um item que continua perto do fim dispara a próxima página ao fim da carga (D-06)")
    func pedidoAdiadoAtendido() async {
        let salvo = PaginaPosts(itens: p1.itens, proximoCursor: "p2")
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte(salvo: salvo), limiar: 1)

        await fonte.segurar()
        let carga = Task { await paginator.loadFirst() }
        await fonte.esperarPedidosEmEspera(1)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        #expect(await fonte.pedidos.map(\.cursor) == [nil])
        await fonte.soltar()
        await carga.value
        // p1 voltou da rede e o item 4 continua no fim: a carga atende o pedido e traz p2.
        #expect(await fonte.pedidos.map(\.cursor) == [nil, "p2"])
        #expect(paginator.state.itens.count == 8)
    }

    @Test("Itens vistos no salvo, longe do fim dele, valem quando a rede encurta a lista (CT-05)")
    func pedidoNoMeioDoSalvo() async {
        let salvo = PaginaPosts(itens: p1.itens + p2.itens + p3.itens, proximoCursor: nil)
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte(salvo: salvo), limiar: 1)

        await fonte.segurar()
        let carga = Task { await paginator.loadFirst() }
        await fonte.esperarPedidosEmEspera(1)
        // O 4º post está no meio das 3 páginas salvas; o 5º some quando só a p1 volta da rede.
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[4].id)
        #expect(await fonte.pedidos.map(\.cursor) == [nil])
        await fonte.soltar()
        await carga.value
        // A linha do 4º já está na tela e não avisa de novo: sem guardar o pedido, a lista travava aqui.
        #expect(await fonte.pedidos.map(\.cursor) == [nil, "p2"])
        #expect(paginator.state.itens.count == 8)
    }

    @Test("Refresh: primeira página ignorando cache, substitui a lista e libera os cursores")
    func refresh() async {
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte())
        await paginator.loadFirst()
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        #expect(paginator.state.itens.count == 8)

        await paginator.refresh()
        #expect(paginator.state.itens.count == 4)
        #expect(!paginator.state.atualizando)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)
        #expect(paginator.state.itens.count == 8)
        #expect(await fonte.pedidos.map(\.politica) == [.padrao, .padrao, .ignorarCache, .padrao])
    }

    @Test("Refresh no meio de uma próxima página descarta a resposta velha")
    func refreshDescartaVelha() async {
        let fonte = FonteDeTeste(paginas: paginas)
        let paginator = CursorPaginator(source: fonte.fonte())
        await paginator.loadFirst()

        await fonte.segurar()
        let ultimo = paginator.state.itens[3].id
        let proxima = Task { await paginator.loadNextIfNeeded(atual: ultimo) }
        await fonte.esperarPedidosEmEspera(1)
        let refresh = Task { await paginator.refresh() }
        await fonte.esperarPedidosEmEspera(2)
        #expect(paginator.state.atualizando)
        await fonte.soltar()
        await proxima.value
        await refresh.value

        #expect(paginator.state.itens == p1.itens)
        #expect(paginator.state.status == .ocioso)
        await paginator.loadNextIfNeeded(atual: paginator.state.itens[3].id)   // p2 não ficou travado
        #expect(paginator.state.itens.count == 8)
    }

    @Test("Refresh durante o loadFirst cancela a busca em curso: nunca duas primeiras páginas no ar")
    func refreshCancelaPrimeiraEmCurso() async {
        let chamadas = Contador()
        let canceladas = Contador()
        let p1 = p1
        let paginator = CursorPaginator(source: PageSource<Post>(fetch: { _, _ in
            chamadas.somar()
            if chamadas.valor == 1 {
                do { try await Task.sleep(for: .seconds(30)) } catch { canceladas.somar(); throw error }
            }
            return p1
        }))
        let primeira = Task { await paginator.loadFirst() }
        while chamadas.valor < 1 { await Task.yield() }

        await paginator.refresh()
        await primeira.value
        #expect(canceladas.valor == 1)
        #expect(chamadas.valor == 2)
        #expect(paginator.state.itens == p1.itens)
        #expect(paginator.state.status == .ocioso)
        #expect(!paginator.state.atualizando)
    }

    @Test("Refresh cancelado com a lista no fim volta ao fim (não vira 'ocioso')")
    func cancelamentoRestauraStatus() async {
        let cancelar = Mutex(false)
        let unica = Pagina(itens: p1.itens, proximoCursor: nil)
        let paginator = CursorPaginator(source: PageSource<Post>(fetch: { _, _ in
            if cancelar.withLock({ $0 }) { throw CancellationError() }
            return unica
        }))
        await paginator.loadFirst()
        #expect(paginator.state.status == .fim)

        cancelar.withLock { $0 = true }
        await paginator.refresh()
        #expect(paginator.state.status == .fim)
        #expect(paginator.state.itens == p1.itens)
        #expect(paginator.state.erro == nil)
    }

    @Test("Cancelamento (a tela saiu) não vira erro e a próxima aparição tenta de novo")
    func cancelamento() async {
        let chamadas = Contador()
        let paginator = CursorPaginator(source: PageSource<Post>(fetch: { _, _ in
            chamadas.somar()
            throw CancellationError()
        }))
        await paginator.loadFirst()
        #expect(paginator.state.status == .ocioso)
        #expect(paginator.state.erro == nil)
        await paginator.loadFirst()
        #expect(chamadas.valor == 2)
    }
}

final class Contador: Sendable {
    private let total = Mutex(0)
    func somar() { total.withLock { $0 += 1 } }
    var valor: Int { total.withLock { $0 } }
}
