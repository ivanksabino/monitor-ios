import APIClient
import Database
import Domain
import Foundation

/// `EntendaRepository` com cache na tabela `conteudo` (chave = rota da API) e revalidação na rede.
///
/// O conteúdo editorial vale **7 dias** a partir de quando foi salvo: depois disso conta como "nada salvo" (a tela
/// mostra o esqueleto e vai à rede) e a linha vencida é apagada na próxima gravação.
public struct DefaultEntendaRepository: EntendaRepository {
    /// Validade do cache editorial (contrato 04: 7 dias).
    public static let validade: TimeInterval = 7 * 24 * 60 * 60

    /// Chave da tabela `conteudo` para `GET /v1/entenda`.
    public static let rotaEntenda = "/v1/entenda"

    /// Chave da tabela `conteudo` para `GET /v1/entenda/leituras/{id}`.
    public static func rotaLeitura(_ id: String) -> String { "/v1/entenda/leituras/\(id)" }

    private let client: HTTPClient
    private let database: AppDatabase
    private let agora: @Sendable () -> Date

    /// - Parameter agora: relógio (os testes avançam o tempo para vencer o cache).
    public init(client: HTTPClient, database: AppDatabase, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.database = database
        self.agora = agora
    }

    public func entendaSalvo() async -> Entenda? {
        guard let json = await salvo(Self.rotaEntenda) else { return nil }
        // Cache ilegível (formato antigo, JSON corrompido) conta como "não salvo": a rede repõe.
        return (try? CacheJSON.decode(EntendaDTO.self, from: json)).map(Entenda.init(dto:))
    }

    public func buscarEntenda(politica: PoliticaRede) async throws -> Entenda {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.entenda(cachePolicy: politica.cachePolicy))
        }
        try await guardar(dto, rota: Self.rotaEntenda)
        return Entenda(dto: dto)
    }

    public func leituraSalva(_ id: String) async -> Leitura? {
        guard let json = await salvo(Self.rotaLeitura(id)) else { return nil }
        return (try? CacheJSON.decode(LeituraDTO.self, from: json)).map { Leitura(dto: $0, id: id) }
    }

    public func buscarLeitura(_ id: String, politica: PoliticaRede) async throws -> Leitura {
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(.leitura(id, cachePolicy: politica.cachePolicy))
        }
        try await guardar(dto, rota: Self.rotaLeitura(id))
        return Leitura(dto: dto, id: id)
    }

    // MARK: - Apoio

    /// JSON salvo da rota, se ainda vale.
    private func salvo(_ rota: String) async -> String? {
        guard let registro = try? await database.conteudo(rota: rota),
              agora().timeIntervalSince(registro.salvoEm) < Self.validade
        else { return nil }
        return registro.json
    }

    private func guardar(_ dto: some Encodable, rota: String) async throws {
        let agora = agora()
        let registro = ConteudoRecord(rota: rota, json: try CacheJSON.encode(dto), salvoEm: agora)
        try await noBanco {
            try await database.salvarConteudo(registro)
            try await database.apagarConteudo(salvoAntesDe: agora.addingTimeInterval(-Self.validade))
        }
    }
}
