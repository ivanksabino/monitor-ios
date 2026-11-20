import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Testing
import TestSupport

/// Seção Dinheiro: mapeamento DTO → entidade e `DefaultDinheiroRepository` (cache SQLite + rede das fixtures).
@Suite("Dinheiro: mapeamento e repositório")
struct DinheiroRepositoryTests {
    private func dto(_ arquivo: String) throws -> DinheiroDTO {
        try JSONDecoder.api.decode(DinheiroDTO.self, from: ContractFixtures.data(named: arquivo))
    }

    @Test("cam-1001 vira a entidade com os valores do contrato")
    func mapeamento() throws {
        let dinheiro = DinheiroDaPessoa(dto: try dto("dinheiro_cam-1001.json"))
        #expect(dinheiro.pessoaID == "cam-1001")
        #expect(dinheiro.casa == .camara)
        #expect(dinheiro.cota.total == Dinheiro(centavos: 11_234_018))
        #expect(dinheiro.cota.meses.first?.mes == AnoMes(ano: 2027, mes: 1))
        #expect(dinheiro.cota.meses.last?.mes == AnoMes(ano: 2027, mes: 10))
        #expect(dinheiro.cota.notasURL == URL(string: "https://www.camara.leg.br"))
        #expect(dinheiro.emendas.outros == OutrosMunicipios(municipios: 11, pagas: Dinheiro(centavos: 40_000_000)))
        #expect(dinheiro.patrimonio.variacaoPct == 27)
        #expect(dinheiro.fontes.map(\.frequencia) == [.diaria, .semanal, .porEleicao])
        #expect(dinheiro.atualizadoEm == iso("2027-11-19T06:00:00-03:00"))
        #expect(!dinheiro.vazio)
    }

    @Test("sen-2001 é do Senado; fixture vazia vira o estado vazio")
    func casaEVazio() throws {
        #expect(DinheiroDaPessoa(dto: try dto("dinheiro_sen-2001.json")).casa == .senado)
        let vazio = DinheiroDaPessoa(dto: try dto("dinheiro_cam-1001_vazio.json"))
        #expect(vazio.vazio)
        #expect(vazio.cota.vazia && vazio.emendas.vazia && vazio.patrimonio.vazio)
    }

    @Test("Casa desconhecida usa os textos da Câmara; AnoMes só aceita AAAA-MM")
    func tolerancia() {
        #expect(Casa(texto: "assembleia") == .camara)
        #expect(AnoMes(texto: "2027-03") == AnoMes(ano: 2027, mes: 3))
        #expect(AnoMes(texto: "2027-13") == nil)
        #expect(AnoMes(texto: "2027-3") == nil)
        #expect(AnoMes(texto: "março") == nil)
        #expect(AnoMes(ano: 2027, mes: 3).texto == "2027-03")
        #expect(AnoMes(ano: 2026, mes: 12) < AnoMes(ano: 2027, mes: 1))
    }

    @Test("Revalidar grava no cache; o salvo e a observação veem a versão da rede")
    func revalidaEGrava() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.dinheiroSalvo("cam-1001") == nil)

        var observacao = repo.observarDinheiro("cam-1001").makeAsyncIterator()
        #expect(await observacao.next() == .some(nil))

        let novo = try await repo.revalidarDinheiro("cam-1001", politica: .padrao)
        #expect(novo.cota.total.centavos == 11_234_018)
        #expect(await repo.dinheiroSalvo("cam-1001") == novo)
        #expect(await observacao.next() == .some(novo))

        let registro = try #require(try await ambiente.database.dinheiro(pessoaId: "cam-1001"))
        #expect(registro.ano == 2027)
        #expect(registro.atualizadoEm == iso("2027-11-19T06:00:00-03:00"))
    }

    @Test("Rede fora (503) lança AppError e não apaga o cache")
    func redeFora() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        let salvo = try await repo.revalidarDinheiro("sen-2001", politica: .padrao)

        ambiente.falhar(true)
        await #expect(throws: AppError.servidorIndisponivel) {
            _ = try await repo.revalidarDinheiro("sen-2001", politica: .ignorarCache)
        }
        #expect(await repo.dinheiroSalvo("sen-2001") == salvo)
    }

    @Test("Cache ilegível conta como não salvo")
    func cacheIlegivel() async throws {
        let ambiente = try AmbienteDeTeste()
        try await ambiente.database.salvarDinheiro(DinheiroRecord(pessoaId: "cam-1001", ano: 2027, json: "{", atualizadoEm: .now))
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.dinheiroSalvo("cam-1001") == nil)
    }
}
