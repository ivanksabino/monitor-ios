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
        #expect(dinheiro.cota?.total == Dinheiro(centavos: 11_234_018))
        #expect(dinheiro.cota?.meses.first?.mes == AnoMes(ano: 2027, mes: 1))
        #expect(dinheiro.cota?.meses.last?.mes == AnoMes(ano: 2027, mes: 10))
        #expect(dinheiro.cota?.notasURL == URL(string: "https://www.camara.leg.br"))
        #expect(dinheiro.emendas?.outros == OutrosDestinos(destinos: 2, pagas: Dinheiro(centavos: 40_000_000)))
        #expect(dinheiro.emendas?.porDestino.map(\.uf) == ["PB", "PB", nil])
        #expect(dinheiro.emendas?.nota == nil)
        #expect(dinheiro.patrimonio?.variacaoPct == 27)
        #expect(dinheiro.fontes.map(\.frequencia) == [.diaria, .semanal, .porEleicao])
        #expect(dinheiro.atualizadoEm == iso("2027-11-19T06:00:00-03:00"))
        #expect(!dinheiro.vazio)
    }

    @Test("sen-2001 é do Senado; fixture vazia vira o estado vazio")
    func casaEVazio() throws {
        #expect(DinheiroDaPessoa(dto: try dto("dinheiro_sen-2001.json")).casa == .senado)
        let vazio = DinheiroDaPessoa(dto: try dto("dinheiro_cam-1001_vazio.json"))
        #expect(vazio.vazio)
        #expect(vazio.cota?.vazia == true && vazio.emendas?.vazia == true && vazio.patrimonio?.vazio == true)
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
        #expect(novo.cota?.total.centavos == 11_234_018)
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

    @Test("Parcial (D-41, D-42): bloco ausente fica nil, CPF chega ao domínio, e o cache guarda a diferença")
    func parcial() async throws {
        let dto = try dto("dinheiro_cam-1001_parcial.json")
        let dinheiro = DinheiroDaPessoa(dto: dto)
        #expect(dinheiro.emendas == nil)
        #expect(dinheiro.cota != nil && dinheiro.patrimonio != nil)
        #expect(!dinheiro.vazio)
        #expect(dinheiro.cota?.fornecedores.map(\.cpf) == [nil, "111.222.333-00", nil])

        let ambiente = try AmbienteDeTeste()
        try await ambiente.database.salvarDinheiro(DinheiroRecord(dto: dto))
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.dinheiroSalvo("cam-1001") == dinheiro)
    }

    @Test("CPF em branco conta como ausente")
    func cpfEmBranco() throws {
        let texto = String(decoding: try ContractFixtures.data(named: "dinheiro_cam-1001_parcial.json"), as: UTF8.self)
            .replacingOccurrences(of: "111.222.333-00", with: " ")
        let dto = try JSONDecoder.api.decode(DinheiroDTO.self, from: Data(texto.utf8))
        #expect(DinheiroDaPessoa(dto: dto).cota?.fornecedores.map(\.cpf) == [nil, nil, nil])
    }

    @Test("Nota das emendas chega ao domínio; em branco conta como ausente")
    func notaDasEmendas() throws {
        let nota = "Inclui 1 emenda reindicada, de autoria original de Carlos Menezes."
        #expect(DinheiroDaPessoa(dto: try dto("dinheiro_sen-2001.json")).emendas?.nota == nota)
        let texto = String(decoding: try ContractFixtures.data(named: "dinheiro_sen-2001.json"), as: UTF8.self)
            .replacingOccurrences(of: nota, with: " ")
        let emBranco = DinheiroDaPessoa(dto: try JSONDecoder.api.decode(DinheiroDTO.self, from: Data(texto.utf8)))
        #expect(emBranco.emendas != nil && emBranco.emendas?.nota == nil)
    }

    @Test("Payload salvo pela versão anterior, sem emendas e sem cpf, continua legível")
    func cacheAntigo() async throws {
        // Texto fixo, no formato que a versão anterior gravava: não gerar com o DTO atual.
        let json = #"""
        {"ano":2027,"atualizado_em":"2027-11-19T09:00:00Z","casa":"camara",
        "cota":{"categorias":[{"centavos":100,"id":"passagens","nome":"Passagens aéreas"}],
        "fornecedores":[{"categoria":"Passagens","centavos":100,"id":"f1","nome":"Agência Voa Mais Ltda","notas":1}],
        "media_mensal_centavos":100,"meses":[{"centavos":100,"mes":"2027-01"}],"notas_total":1,"total_centavos":100},
        "fontes":[],"patrimonio":{"declaracoes":[{"centavos":98000000,"eleicao":2022}]},"pessoa_id":"cam-1001"}
        """#
        let ambiente = try AmbienteDeTeste()
        try await ambiente.database.salvarDinheiro(DinheiroRecord(pessoaId: "cam-1001", ano: 2027, json: json, atualizadoEm: .now))
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        let salvo = try #require(await repo.dinheiroSalvo("cam-1001"))
        #expect(salvo.cota?.total.centavos == 100)
        #expect(salvo.cota?.fornecedores.map(\.cpf) == [nil])
        #expect(salvo.emendas == nil)
        #expect(salvo.patrimonio?.declaracoes.count == 1)
    }

    @Test("Cache ilegível conta como não salvo")
    func cacheIlegivel() async throws {
        let ambiente = try AmbienteDeTeste()
        try await ambiente.database.salvarDinheiro(DinheiroRecord(pessoaId: "cam-1001", ano: 2027, json: "{", atualizadoEm: .now))
        let repo = DefaultDinheiroRepository(client: ambiente.client, database: ambiente.database)
        #expect(await repo.dinheiroSalvo("cam-1001") == nil)
    }
}
