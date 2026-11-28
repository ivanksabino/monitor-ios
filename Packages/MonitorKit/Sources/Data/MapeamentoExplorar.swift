import APIClient
import Database
import Domain
import Foundation

// Mapeamento da aba Explorar: DTO (APIClient) → entidade (Domain) e DTO ↔ registro (Database).

extension PessoaComPresenca {
    /// Cargo fora do contrato não tem como ser mostrado: `.dadosInvalidos` (quem chama pula o item).
    public init(dto: PessoaComPresencaDTO) throws(AppError) {
        let resumo = try PessoaResumo(dto: PessoaResumoDTO(
            id: dto.id, nome: dto.nome, cargo: dto.cargo, partido: dto.partido, uf: dto.uf, iniciais: dto.iniciais
        ))
        self.init(pessoa: resumo, presencaPct: dto.presencaPct)
    }

    /// Itens de uma lista do contrato; item com cargo desconhecido é pulado (a lista não quebra por um item).
    static func lista(_ dtos: [PessoaComPresencaDTO]) -> [PessoaComPresenca] {
        dtos.compactMap { try? PessoaComPresenca(dto: $0) }
    }
}

extension Bancada {
    /// Casa fora do contrato → Câmara (como na seção Dinheiro).
    public init(dto: BancadaDTO) {
        self.init(
            uf: dto.uf,
            casa: Casa(texto: dto.casa),
            total: dto.total,
            itens: PessoaComPresenca.lista(dto.itens),
            proximoCursor: dto.proximoCursor,
            atualizadoEm: dto.atualizadoEm
        )
    }

    /// Junta as páginas salvas, em ordem (sem repetir id), com o cursor da última. Página ilegível encerra a
    /// lista ali: o que vem depois dela não tem como se encaixar.
    init?(paginas: [BancadaPaginaRecord]) {
        guard let primeira = paginas.first, let casa = Casa(rawValue: primeira.casa) else { return nil }
        var itens: [PessoaComPresenca] = []
        var vistos = Set<Pessoa.ID>()
        var proximoCursor: String? = primeira.proximoCursor
        for (indice, pagina) in paginas.enumerated() {
            guard let dtos = try? CacheJSON.decode([PessoaComPresencaDTO].self, from: pagina.itens) else {
                if indice == 0 { return nil }
                break
            }
            itens += PessoaComPresenca.lista(dtos).filter { vistos.insert($0.id).inserted }
            proximoCursor = pagina.proximoCursor
        }
        self.init(
            uf: primeira.uf, casa: casa, total: primeira.total, itens: itens,
            proximoCursor: proximoCursor, atualizadoEm: primeira.atualizadoEm
        )
    }
}

extension BancadaPaginaRecord {
    /// A `ordem` é decidida pelo banco ao gravar (`salvarPaginaBancada`).
    init(dto: BancadaDTO, uf: String, casa: Casa, cursor: String?, salvoEm: Date) throws(AppError) {
        self.init(
            uf: uf, casa: casa.rawValue, ordem: 0, cursor: cursor, proximoCursor: dto.proximoCursor,
            total: dto.total, itens: try CacheJSON.encode(dto.itens), atualizadoEm: dto.atualizadoEm, salvoEm: salvoEm
        )
    }
}
