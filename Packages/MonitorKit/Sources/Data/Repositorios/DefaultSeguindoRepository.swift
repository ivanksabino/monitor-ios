import APIClient
import Database
import Domain
import Foundation

/// `SeguindoRepository`: a lista de seguidos vive **só no aparelho** (tabela `seguido`); a rede só recebe
/// o `POST`/`DELETE /v1/seguindo/{id}` do contrato. Envios pendentes ficam em `fila_envio` (tipo `seguir`).
public struct DefaultSeguindoRepository: SeguindoRepository {
    static let tipoFila = "seguir"
    static let chaveImportacao = "seguidos_importados"

    private let client: HTTPClient
    private let database: AppDatabase
    private let agora: @Sendable () -> Date

    public init(client: HTTPClient, database: AppDatabase, agora: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.database = database
        self.agora = agora
    }

    public func estaSeguindo(_ id: Pessoa.ID) async throws -> Bool {
        try await noBanco { try await database.estaSeguindo(pessoaId: id.rawValue) }
    }

    public func marcar(_ pessoa: PessoaResumo, seguindo: Bool) async throws {
        let registro = SeguidoRecord(pessoa, seguidoEm: agora())
        try await noBanco {
            if seguindo {
                try await database.salvarSeguido(registro)
            } else {
                try await database.removerSeguido(pessoaId: registro.pessoaId)
            }
        }
    }

    public func enviar(_ id: Pessoa.ID, seguindo: Bool) async throws {
        let client = client
        _ = try await chamarAPI { () async throws(NetworkError) in
            try await client.send(seguindo ? .seguir(id.rawValue) : .deixarDeSeguir(id.rawValue))
        }
    }

    public func enfileirar(_ envio: EnvioPendente) async throws {
        let payload = try CacheJSON.encode(EnvioSeguirPayload(pessoa: PessoaResumoDTO(envio.pessoa), seguir: envio.seguir))
        let registro = FilaEnvioRecord(
            tipo: Self.tipoFila, alvoId: envio.pessoa.id.rawValue, payload: payload,
            tentativas: envio.tentativas, criadoEm: envio.criadoEm
        )
        try await noBanco { try await database.enfileirar(registro) }
    }

    public func removerDaFila(_ id: Pessoa.ID) async throws {
        try await noBanco { try await database.removerDaFila(tipo: Self.tipoFila, alvoId: id.rawValue) }
    }

    public func pendentes() async throws -> [EnvioPendente] {
        let registros = try await noBanco { try await database.fila(tipo: Self.tipoFila) }
        return registros.compactMap { registro in
            guard let payload = try? CacheJSON.decode(EnvioSeguirPayload.self, from: registro.payload),
                  let pessoa = try? PessoaResumo(dto: payload.pessoa)
            else { return nil }
            return EnvioPendente(pessoa: pessoa, seguir: payload.seguir, tentativas: registro.tentativas, criadoEm: registro.criadoEm)
        }
    }

    public func observarSeguidos() -> AsyncStream<[PessoaResumo]> {
        database.observarSeguidos().mapeado { registros in registros.compactMap { try? $0.pessoa() } }
    }

    public func observarSeguindo(_ id: Pessoa.ID) -> AsyncStream<Bool> {
        database.observarSeguindo(pessoaId: id.rawValue).mapeado { $0 }
    }

    /// Primeira abertura: traz a lista de `GET /v1/seguindo` para o aparelho, **uma vez só**. Depois disso a
    /// lista é só local (seguir/deixar de seguir no app nunca é sobrescrito pelo servidor).
    /// - Returns: `true` se importou agora.
    @discardableResult
    public func importarSeguidosIniciais() async throws -> Bool {
        if try await noBanco({ try await database.metadado(Self.chaveImportacao) }) != nil { return false }
        let client = client
        let dto = try await chamarAPI { () async throws(NetworkError) in try await client.send(.seguindo) }
        let base = agora()
        let registros = dto.itens.enumerated().compactMap { posicao, item -> SeguidoRecord? in
            guard let pessoa = try? PessoaResumo(dto: item) else { return nil }
            // Mantém a ordem do servidor (seguido_em crescente).
            return SeguidoRecord(pessoa, seguidoEm: base.addingTimeInterval(Double(posicao) / 1000))
        }
        // Tudo ou nada: os seguidos e a marca de "importado" entram na mesma transação.
        return try await noBanco {
            try await database.importarSeguidos(
                registros, marca: Self.chaveImportacao, valor: ISO8601DateFormatter().string(from: base)
            )
        }
    }
}

/// `payload` de uma entrada `seguir` em `fila_envio`.
struct EnvioSeguirPayload: Codable {
    let pessoa: PessoaResumoDTO
    let seguir: Bool
}
