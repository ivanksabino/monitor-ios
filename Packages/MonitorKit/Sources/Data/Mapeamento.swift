import APIClient
import Database
import Domain
import Foundation

// Mapeamento DTO (APIClient) → entidade (Domain) e entidade/DTO ↔ registro (Database).
// Fica no Data porque é o único módulo que enxerga os três (o APIClient não conhece o Domain).

// MARK: - DTO → entidade

extension PessoaResumo {
    /// Cargo fora do contrato não tem como ser mostrado: `.dadosInvalidos`.
    public init(dto: PessoaResumoDTO) throws(AppError) {
        guard let cargo = Cargo(rawValue: dto.cargo) else { throw .dadosInvalidos }
        self.init(id: .init(dto.id), nome: dto.nome, cargo: cargo, partido: dto.partido, uf: dto.uf, iniciais: dto.iniciais)
    }
}

extension Pessoa {
    public init(dto: PessoaDTO) throws(AppError) {
        guard let cargo = Cargo(rawValue: dto.cargo) else { throw .dadosInvalidos }
        self.init(
            id: .init(dto.id),
            nome: dto.nome,
            cargo: cargo,
            partido: dto.partido,
            uf: dto.uf,
            iniciais: dto.iniciais,
            emExercicio: dto.emExercicio,
            mandato: Mandato(inicio: dto.mandato.inicio, fim: dto.mandato.fim, numero: dto.mandato.numero),
            resumo: dto.resumo.map(ResumoMandato.init(dto:)),
            numeros: dto.numeros.map(NumerosMandato.init(dto:)),
            atualizadoEm: dto.atualizadoEm
        )
    }
}

// D-39: campo ausente continua ausente (`nil`); zero do servidor continua zero.

extension ResumoMandato {
    init(dto: PessoaDTO.ResumoDTO) {
        self.init(
            ano: dto.ano,
            presencaPct: dto.presencaPct,
            projetosApresentados: dto.projetosApresentados,
            cota: dto.cotaCentavos.map(Dinheiro.init(centavos:)),
            emendasEmpenhadas: dto.emendasEmpenhadasCentavos.map(Dinheiro.init(centavos:))
        )
    }
}

extension NumerosMandato {
    init(dto: PessoaDTO.NumerosDTO) {
        self.init(
            presencaUltimas: dto.presencaUltimas,
            cota: dto.cotaCentavos.map(Dinheiro.init(centavos:)),
            emendasPagas: dto.emendasPagasCentavos.map(Dinheiro.init(centavos:)),
            emendasEmpenhadas: dto.emendasEmpenhadasCentavos.map(Dinheiro.init(centavos:)),
            patrimonioTSE: dto.patrimonioTse.flatMap(Patrimonio.init(dto:)),
            votouComPartidoPct: dto.votouComPartidoPct,
            fontes: dto.fontes ?? []
        )
    }
}

extension Patrimonio {
    /// Sem o ano ou sem o valor não há patrimônio para mostrar.
    init?(dto: PessoaDTO.PatrimonioDTO) {
        guard let ano = dto.ano, let centavos = dto.centavos else { return nil }
        self.init(ano: ano, valor: Dinheiro(centavos: centavos))
    }
}

extension Post.Bloco {
    /// Bloco desconhecido vira `nil` (é ignorado).
    public init?(dto: BlocoDTO) {
        switch dto {
        case .placar(let sim, let nao, let abstencao): self = .placar(sim: sim, nao: nao, abstencao: abstencao)
        case .valorDestaque(let centavos, let rotulo): self = .valorDestaque(Dinheiro(centavos: centavos), rotulo: rotulo)
        case .fonte(let texto, let url): self = .fonte(texto: texto, url: url.flatMap(URL.init(string:)))
        case .desconhecido: return nil
        }
    }
}

extension Post {
    /// Tipo desconhecido vira `.desconhecido(tipo)` (card genérico); bloco desconhecido some.
    public init(dto: PostDTO) {
        self.init(
            id: .init(dto.id),
            tipo: Tipo(rawValue: dto.tipo),
            pessoaID: .init(dto.pessoaId),
            publicadoEm: dto.publicadoEm,
            titulo: dto.titulo,
            corpo: dto.corpo,
            blocos: dto.blocos.compactMap(Bloco.init(dto:)),
            temExplicacao: dto.temExplicacao
        )
    }
}

extension Pagina where Item == Post {
    public init(dto: PaginaPostsDTO) {
        self.init(itens: dto.itens.map(Post.init(dto:)), proximoCursor: dto.proximoCursor)
    }
}

// MARK: - Cache (registro do banco)

/// Formato dos JSON guardados no banco: o mesmo do contrato, para o cache ser lido pelo mesmo mapeamento.
enum CacheJSON {
    static func encode<Valor: Encodable>(_ valor: Valor) throws(AppError) -> String {
        do {
            return String(decoding: try JSONEncoder.api.encode(valor), as: UTF8.self)
        } catch {
            throw .dadosInvalidos
        }
    }

    static func decode<Valor: Decodable>(_ tipo: Valor.Type, from texto: String) throws(AppError) -> Valor {
        do {
            return try JSONDecoder.api.decode(tipo, from: Data(texto.utf8))
        } catch {
            throw .dadosInvalidos
        }
    }
}

extension PessoaRecord {
    init(dto: PessoaDTO, salvoEm: Date) throws(AppError) {
        self.init(id: dto.id, nome: dto.nome, dados: try CacheJSON.encode(dto), atualizadoEm: dto.atualizadoEm, salvoEm: salvoEm)
    }

    func pessoa() throws(AppError) -> Pessoa {
        try Pessoa(dto: CacheJSON.decode(PessoaDTO.self, from: dados))
    }
}

extension PostRecord {
    /// Guarda os blocos decodificados. Bloco desconhecido fica só com o `tipo` (os campos se perdem): uma versão
    /// nova do app que passe a entender esse tipo só o mostra depois que a página for revalidada na rede.
    init(dto: PostDTO, salvoEm: Date) throws(AppError) {
        self.init(
            id: dto.id, pessoaId: dto.pessoaId, tipo: dto.tipo, publicadoEm: dto.publicadoEm, titulo: dto.titulo,
            corpo: dto.corpo, blocos: try CacheJSON.encode(dto.blocos), temExplicacao: dto.temExplicacao, salvoEm: salvoEm
        )
    }

    func post() throws(AppError) -> Post {
        Post(dto: PostDTO(
            id: id, tipo: tipo, pessoaId: pessoaId, publicadoEm: publicadoEm, titulo: titulo, corpo: corpo,
            blocos: try CacheJSON.decode([BlocoDTO].self, from: blocos), temExplicacao: temExplicacao
        ))
    }
}

extension SeguidoRecord {
    init(_ pessoa: PessoaResumo, seguidoEm: Date) {
        self.init(
            pessoaId: pessoa.id.rawValue, nome: pessoa.nome, cargo: pessoa.cargo.rawValue,
            partido: pessoa.partido, uf: pessoa.uf, iniciais: pessoa.iniciais, seguidoEm: seguidoEm
        )
    }

    func pessoa() throws(AppError) -> PessoaResumo {
        try PessoaResumo(dto: PessoaResumoDTO(id: pessoaId, nome: nome, cargo: cargo, partido: partido, uf: uf, iniciais: iniciais))
    }
}

extension PessoaResumoDTO {
    init(_ pessoa: PessoaResumo) {
        self.init(
            id: pessoa.id.rawValue, nome: pessoa.nome, cargo: pessoa.cargo.rawValue,
            partido: pessoa.partido, uf: pessoa.uf, iniciais: pessoa.iniciais
        )
    }
}
