import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Testing
import TestSupport

/// Aba Explorar: `DefaultBancadaRepository` (cache na tabela `bancada` + rede das fixtures), `DefaultBuscaRepository`
/// e o `CursorPaginator` da tela "Bancada", pela pilha de rede real.
@Suite("Explorar: repositórios de bancada e busca")
struct ExplorarRepositoryTests {
    @Test("PB/Câmara: primeira página com 8 de 12, ordem alfabética, presença e total; cache guarda a página")
    func bancadaPrimeiraPagina() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBancadaRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.bancadaSalva(uf: "PB", casa: .camara) == nil)

        let bancada = try await repo.buscarBancada(uf: "PB", casa: .camara, cursor: nil, politica: .padrao)
        #expect(bancada.total == 12)
        #expect(bancada.itens.count == 8)
        #expect(bancada.proximoCursor == "p2")
        #expect(bancada.itens.first?.pessoa.nome == "Ana Ribeiro")
        #expect(bancada.itens.first?.presencaPct == 92)
        #expect(bancada.itens.first?.pessoa.cargo == .deputadaFederal)
        #expect(bancada.atualizadoEm == iso("2027-03-12T18:40:00-03:00"))

        let salva = try #require(await repo.bancadaSalva(uf: "PB", casa: .camara))
        #expect(salva == bancada)
        #expect(await repo.bancadaSalva(uf: "PB", casa: .senado) == nil)
    }

    @Test("Página 2 entra depois da 1 no cache; a primeira de novo recomeça a lista")
    func bancadaPaginasNoCache() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBancadaRepository(client: ambiente.client, database: ambiente.database)
        _ = try await repo.buscarBancada(uf: "PB", casa: .camara, cursor: nil, politica: .padrao)
        let p2 = try await repo.buscarBancada(uf: "PB", casa: .camara, cursor: "p2", politica: .padrao)
        #expect(p2.itens.count == 4)
        #expect(p2.proximoCursor == nil)

        let salva = try #require(await repo.bancadaSalva(uf: "PB", casa: .camara))
        #expect(salva.itens.count == 12)
        #expect(Set(salva.itens.map(\.id)).count == 12)
        #expect(salva.proximoCursor == nil)

        _ = try await repo.buscarBancada(uf: "PB", casa: .camara, cursor: nil, politica: .ignorarCache)
        #expect(await repo.bancadaSalva(uf: "PB", casa: .camara)?.itens.count == 8)
    }

    @Test("UF sem arquivo responde a bancada vazia; senadores de PE")
    func bancadaVaziaESenado() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBancadaRepository(client: ambiente.client, database: ambiente.database)
        let sp = try await repo.buscarBancada(uf: "SP", casa: .camara, cursor: nil, politica: .padrao)
        #expect(sp.total == 0)
        #expect(sp.itens.isEmpty)
        #expect(sp.proximoCursor == nil)
        #expect(sp.atualizadoEm == nil)

        let pe = try await repo.buscarBancada(uf: "PE", casa: .senado, cursor: nil, politica: .padrao)
        #expect(pe.total == 3)
        #expect(pe.casa == .senado)
        #expect(pe.itens.allSatisfy { [.senador, .senadora].contains($0.pessoa.cargo) })
    }

    @Test("Sem rede: erro de domínio e o cache continua")
    func bancadaSemRede() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBancadaRepository(client: ambiente.client, database: ambiente.database)
        _ = try await repo.buscarBancada(uf: "PE", casa: .camara, cursor: nil, politica: .padrao)
        ambiente.falhar(true)
        await #expect(throws: AppError.servidorIndisponivel) {
            try await repo.buscarBancada(uf: "PE", casa: .camara, cursor: nil, politica: .ignorarCache)
        }
        #expect(await repo.bancadaSalva(uf: "PE", casa: .camara)?.total == 5)
    }

    @Test("Paginator da tela Bancada: 12 deputados da PB em duas páginas, até o fim")
    @MainActor
    func paginatorAteOFim() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBancadaRepository(client: ambiente.client, database: ambiente.database)
        let paginator = CursorPaginator(source: .bancada(uf: "PB", casa: .camara, repository: repo), limiar: 1)
        await paginator.loadFirst()
        #expect(paginator.state.itens.count == 8)
        #expect(paginator.state.status == .ocioso)
        await paginator.loadNextIfNeeded(atual: try #require(paginator.state.itens.last?.id))
        #expect(paginator.state.itens.count == 12)
        #expect(paginator.state.status == .fim)
    }

    @Test("Busca: termo com acento e maiúsculas acha a fixture; termo sem arquivo = nenhum resultado",
          arguments: [("ana", 1), ("Paraíba", 15), ("PEX", 8), ("Lúcia", 1), ("fulano de tal", 0)])
    func busca(termo: String, esperados: Int) async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultBuscaRepository(client: ambiente.client)
        let itens = try await repo.buscar(termo)
        #expect(itens.count == esperados)
    }

    @Test("Busca de Farias traz deputada e senadora, com a UF de cada uma")
    func buscaFarias() async throws {
        let ambiente = try AmbienteDeTeste()
        let itens = try await DefaultBuscaRepository(client: ambiente.client).buscar("farias")
        #expect(itens.count == 2)
        #expect(Set(itens.map(\.pessoa.cargo)) == [.deputadaFederal, .senadora])
        #expect(itens.allSatisfy { !$0.pessoa.uf.isEmpty })
    }

    @Test("Item com cargo fora do contrato é pulado; presença ausente fica nil")
    func mapeamentoTolerante() throws {
        let json = """
        {"uf":"PB","casa":"camara","total":3,"proximo_cursor":null,"itens":[
          {"id":"a","nome":"A","cargo":"deputada_federal","partido":"PEX","uf":"PB","iniciais":"A"},
          {"id":"b","nome":"B","cargo":"vereador","partido":"PEX","uf":"PB","iniciais":"B","presenca_pct":10},
          {"id":"c","nome":"C"}
        ]}
        """
        let dto = try JSONDecoder.api.decode(BancadaDTO.self, from: Data(json.utf8))
        #expect(dto.itens.count == 2)   // "c" malformado
        let bancada = Bancada(dto: dto)
        #expect(bancada.itens.map(\.id) == ["a"])
        #expect(bancada.itens.first?.presencaPct == nil)
    }
}
