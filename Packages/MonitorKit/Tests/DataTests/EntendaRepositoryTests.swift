import APIClient
@testable import Data
import Database
import Domain
import Foundation
import Synchronization
import Testing
import TestSupport

/// Aba Entenda: mapeamento DTO → entidade e `DefaultEntendaRepository` (cache de 7 dias na tabela `conteudo`,
/// chave = rota, + rede das fixtures).
@Suite("Entenda: mapeamento e repositório")
struct EntendaRepositoryTests {
    /// Relógio controlável (o cache vence com o tempo).
    final class Relogio: Sendable {
        private let agora = Mutex(Date(timeIntervalSince1970: 1_804_510_800))
        var data: Date { agora.withLock { $0 } }
        func avancar(dias: Double) { agora.withLock { $0 = $0.addingTimeInterval(dias * 24 * 60 * 60) } }
    }

    private func repositorio(_ ambiente: AmbienteDeTeste, _ relogio: Relogio = Relogio()) -> DefaultEntendaRepository {
        DefaultEntendaRepository(client: ambiente.client, database: ambiente.database, agora: { relogio.data })
    }

    // MARK: - Mapeamento

    @Test("entenda.json vira a entidade: esferas, poderes, blocos, link, mito e leituras")
    func mapeamento() throws {
        let dto = try JSONDecoder.api.decode(EntendaDTO.self, from: ContractFixtures.data(named: "entenda.json"))
        let entenda = Entenda(dto: dto)
        #expect(entenda.esferas.map(\.esfera) == [.federal, .estadual, .municipal])
        #expect(entenda.esfera(.estadual)?.onde == nil)
        let legislativo = try #require(entenda.esfera(.federal)?.poderes[1])
        #expect(legislativo.poder == .legislativo)
        #expect(legislativo.blocos.map(\.tipo) == [.faz, .naoFaz, .deve, .vocePode])
        #expect(legislativo.link == LinkPoder(destino: .explorar, texto: "Ver a bancada do seu estado"))
        let judiciario = try #require(entenda.esfera(.municipal)?.poderes.last)
        #expect(!judiciario.existe)
        #expect(entenda.esfera(.municipal)?.mito?.pergunta == "Vereador pode tapar o buraco da minha rua?")
        #expect(entenda.leituras.count == 3)
        #expect(entenda.atualizadoEm == iso("2027-03-12T18:40:00-03:00"))
    }

    @Test("Bloco de tipo desconhecido fica como .desconhecido (a tela ignora); esfera e poder desconhecidos são pulados")
    func tolerancia() {
        let dto = EntendaDTO(
            atualizadoEm: nil,
            esferas: [
                .init(esfera: "federal", onde: "Brasil", nota: "", poderes: [
                    .init(poder: "executivo", nome: "P", quem: "", existe: true, blocos: [
                        .init(tipo: "faz", texto: "a"), .init(tipo: "artigo", texto: "Art. 84"),
                    ], link: .init(destino: "participe", texto: "Participe")),
                    .init(poder: "moderador", nome: "Poder Moderador", quem: "", existe: false, blocos: [], link: nil),
                ], mito: nil),
                .init(esfera: "distrital", onde: nil, nota: "", poderes: [], mito: nil),
            ],
            leituras: []
        )
        let entenda = Entenda(dto: dto)
        #expect(entenda.esferas.map(\.esfera) == [.federal])
        let poderes = entenda.esfera(.federal)?.poderes ?? []
        #expect(poderes.map(\.poder) == [.executivo])
        #expect(poderes.first?.blocos.map(\.tipo) == [.faz, .desconhecido("artigo")])
        #expect(poderes.first?.link?.destino == .desconhecido("participe"))
    }

    @Test("Leitura: título, blocos conhecidos em ordem (desconhecido descartado), fontes com URL só http(s)")
    func mapeamentoLeitura() throws {
        let dto = try JSONDecoder.api.decode(LeituraDTO.self, from: ContractFixtures.data(named: "leitura_lei-de-acesso.json"))
        let leitura = Leitura(dto: dto, id: "lei-de-acesso")
        #expect(leitura.titulo == "Como pedir informação pública (Lei de Acesso)")
        #expect(leitura.blocos.first == .titulo("Quem pode pedir"))
        #expect(leitura.blocos[1] == .item("Qualquer pessoa, sem precisar dizer o motivo."))
        #expect(leitura.fontes.map(\.texto) == ["Constituição Federal", "Lei de Acesso à Informação (Lei 12.527/2011)"])
        #expect(leitura.fontes.allSatisfy { $0.url != nil })

        let estranho = LeituraDTO(id: nil, titulo: "T", atualizadoEm: nil, blocos: [
            .init(tipo: "paragrafo", texto: "p"), .init(tipo: "video", texto: "v"), .init(tipo: "item", texto: "i"),
        ], fontes: [.init(texto: "local", url: "javascript:alert(1)"), .init(texto: "sem", url: nil)])
        let mapeada = Leitura(dto: estranho, id: "da-rota")
        #expect(mapeada.id == "da-rota")
        #expect(mapeada.blocos == [.paragrafo("p"), .item("i")])
        #expect(mapeada.fontes.allSatisfy { $0.url == nil })
    }

    // MARK: - Repositório

    @Test("Busca na rede e grava na tabela conteudo com a rota como chave; o salvo volta igual")
    func buscarEGravar() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = repositorio(ambiente)
        #expect(await repo.entendaSalvo() == nil)

        let daRede = try await repo.buscarEntenda(politica: .padrao)
        #expect(daRede.esferas.count == 3)
        let registro = try #require(try await ambiente.database.conteudo(rota: "/v1/entenda"))
        #expect(registro.json.contains("\"esferas\""))
        #expect(await repo.entendaSalvo() == daRede)
    }

    @Test("Cache vale 7 dias: com 6 dias ainda aparece; com 7, conta como nada salvo")
    func validade() async throws {
        let ambiente = try AmbienteDeTeste()
        let relogio = Relogio()
        let repo = repositorio(ambiente, relogio)
        _ = try await repo.buscarEntenda(politica: .padrao)
        relogio.avancar(dias: 6)
        #expect(await repo.entendaSalvo() != nil)
        relogio.avancar(dias: 1)
        #expect(await repo.entendaSalvo() == nil)
    }

    @Test("Gravar de novo apaga as linhas vencidas")
    func limpaVencidos() async throws {
        let ambiente = try AmbienteDeTeste()
        let relogio = Relogio()
        let repo = repositorio(ambiente, relogio)
        _ = try await repo.buscarLeitura("quem-resolve", politica: .padrao)
        relogio.avancar(dias: 8)
        _ = try await repo.buscarEntenda(politica: .padrao)
        #expect(try await ambiente.database.conteudo(rota: "/v1/entenda/leituras/quem-resolve") == nil)
        #expect(try await ambiente.database.conteudo(rota: "/v1/entenda") != nil)
    }

    @Test("Offline: a rede falha com AppError e o salvo continua disponível")
    func offline() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = repositorio(ambiente)
        let salvo = try await repo.buscarEntenda(politica: .padrao)
        ambiente.falhar(true)
        await #expect(throws: AppError.self) { try await repo.buscarEntenda(politica: .padrao) }
        #expect(await repo.entendaSalvo() == salvo)
    }

    @Test("Leitura: busca, grava por rota e devolve o salvo; id inexistente → naoEncontrado")
    func leitura() async throws {
        let ambiente = try AmbienteDeTeste()
        let repo = repositorio(ambiente)
        let leitura = try await repo.buscarLeitura("lei-de-acesso", politica: .padrao)
        #expect(leitura.id == "lei-de-acesso")
        #expect(await repo.leituraSalva("lei-de-acesso") == leitura)
        #expect(await repo.leituraSalva("quem-resolve") == nil)
        await #expect(throws: AppError.naoEncontrado) { try await repo.buscarLeitura("nao-existe", politica: .padrao) }
    }

    @Test("Cache ilegível conta como nada salvo")
    func cacheIlegivel() async throws {
        let ambiente = try AmbienteDeTeste()
        let relogio = Relogio()
        try await ambiente.database.salvarConteudo(ConteudoRecord(rota: "/v1/entenda", json: "{ quebrado", salvoEm: relogio.data))
        #expect(await repositorio(ambiente, relogio).entendaSalvo() == nil)
    }
}
