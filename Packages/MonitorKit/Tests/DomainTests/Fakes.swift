import Domain
import Foundation

let anaRibeiro = PessoaResumo(id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR")

func pessoaDeTeste(_ id: Pessoa.ID = "cam-1001", nome: String = "Ana Ribeiro") -> Pessoa {
    Pessoa(
        id: id, nome: nome, cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR", emExercicio: true,
        mandato: Mandato(inicio: 2027, fim: 2031, numero: 1),
        resumo: ResumoMandato(
            ano: 2027, presencaPct: 92, projetosApresentados: 14,
            cota: Dinheiro(centavos: 11_234_018), emendasIndicadas: Dinheiro(centavos: 840_000_000)
        ),
        numeros: NumerosMandato(
            presencaUltimas: Array(repeating: true, count: 20),
            cota: Dinheiro(centavos: 11_234_018),
            emendasPagas: Dinheiro(centavos: 310_000_000),
            emendasIndicadas: Dinheiro(centavos: 840_000_000),
            patrimonioTSE: Patrimonio(ano: 2026, valor: Dinheiro(centavos: 124_000_000)),
            votouComPartidoPct: 94,
            fontes: ["TSE"]
        ),
        atualizadoEm: Date(timeIntervalSince1970: 1_804_887_600)
    )
}

/// `SeguindoRepository` em memória. `respostas` decide o que o servidor responde a cada envio
/// (em ordem; acabou a lista, responde sucesso). Guarda o estado local no momento de cada envio.
actor FakeSeguindoRepository: SeguindoRepository {
    private(set) var seguidos: [PessoaResumo.ID: PessoaResumo] = [:]
    private(set) var fila: [PessoaResumo.ID: EnvioPendente] = [:]
    private(set) var envios: [(id: Pessoa.ID, seguindo: Bool, localNaHora: Bool, naFilaNaHora: Bool)] = []
    private var respostas: [AppError?]

    init(seguindo: [PessoaResumo] = [], respostas: [AppError?] = []) {
        seguidos = Dictionary(uniqueKeysWithValues: seguindo.map { ($0.id, $0) })
        self.respostas = respostas
    }

    func responder(_ respostas: [AppError?]) { self.respostas = respostas }

    func estaSeguindo(_ id: Pessoa.ID) async throws -> Bool { seguidos[id] != nil }

    func marcar(_ pessoa: PessoaResumo, seguindo: Bool) async throws {
        seguidos[pessoa.id] = seguindo ? pessoa : nil
    }

    func enviar(_ id: Pessoa.ID, seguindo: Bool) async throws {
        envios.append((id, seguindo, seguidos[id] != nil, fila[id]?.seguir == seguindo))
        let resposta = respostas.isEmpty ? nil : respostas.removeFirst()
        if let resposta { throw resposta }
    }

    func enfileirar(_ envio: EnvioPendente) async throws { fila[envio.pessoa.id] = envio }
    func removerDaFila(_ id: Pessoa.ID) async throws { fila[id] = nil }
    func pendentes() async throws -> [EnvioPendente] { fila.values.sorted { $0.criadoEm < $1.criadoEm } }

    nonisolated func observarSeguidos() -> AsyncStream<[PessoaResumo]> { AsyncStream { $0.finish() } }
    nonisolated func observarSeguindo(_ id: Pessoa.ID) -> AsyncStream<Bool> { AsyncStream { $0.finish() } }
}

/// `PessoaRepository` em memória: `salva` é o cache; `rede` responde a revalidação.
actor FakePessoaRepository: PessoaRepository {
    var salva: Pessoa?
    var rede: Result<Pessoa, AppError>
    private(set) var politicas: [PoliticaRede] = []

    init(salva: Pessoa?, rede: Result<Pessoa, AppError>) {
        self.salva = salva
        self.rede = rede
    }

    func pessoaSalva(_ id: Pessoa.ID) async -> Pessoa? { salva }

    func revalidarPessoa(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> Pessoa {
        politicas.append(politica)
        let pessoa = try rede.get()
        salva = pessoa
        return pessoa
    }

    nonisolated func observarPessoa(_ id: Pessoa.ID) -> AsyncStream<Pessoa?> { AsyncStream { $0.finish() } }
}

extension AsyncStream {
    func todos() async -> [Element] {
        var valores: [Element] = []
        for await valor in self { valores.append(valor) }
        return valores
    }
}
