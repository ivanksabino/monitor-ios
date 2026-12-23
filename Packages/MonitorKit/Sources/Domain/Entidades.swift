import Foundation

// Entidades do domínio, puras (sem UIKit/SwiftUI e sem conhecer o formato da API).
// O mapeamento DTO → entidade fica no módulo Data (o APIClient não conhece o Domain).

/// Cargo de uma pessoa pública acompanhada.
public enum Cargo: String, Sendable, Hashable, Codable, CaseIterable {
    case deputadaFederal = "deputada_federal"
    case deputadoFederal = "deputado_federal"
    case senadora
    case senador
}

/// Parlamentar acompanhado pelo app (resumo usado em listas e na tabela `seguido`).
public struct PessoaResumo: Sendable, Hashable, Identifiable {
    public typealias ID = Identificador<Pessoa>

    public let id: ID
    public let nome: String
    public let cargo: Cargo
    public let partido: String
    public let uf: String
    public let iniciais: String

    public init(id: ID, nome: String, cargo: Cargo, partido: String, uf: String, iniciais: String) {
        self.id = id
        self.nome = nome
        self.cargo = cargo
        self.partido = partido
        self.uf = uf
        self.iniciais = iniciais
    }
}

/// Mandato atual (anos de início e fim e quantos mandatos a pessoa já teve).
public struct Mandato: Sendable, Hashable {
    public let inicio: Int
    public let fim: Int
    /// 1 = primeiro mandato. `nil` = o servidor ainda não tem o dado (D-39).
    public let numero: Int?

    public init(inicio: Int, fim: Int, numero: Int?) {
        self.inicio = inicio
        self.fim = fim
        self.numero = numero
    }
}

/// Resumo do mandato num ano (aba "Resumo" do Perfil).
/// Campo `nil` = o servidor ainda não tem o dado (D-39): a tela esconde o item. Nunca vira zero.
public struct ResumoMandato: Sendable, Hashable {
    public let ano: Int?
    public let presencaPct: Int?
    public let projetosApresentados: Int?
    public let cota: Dinheiro?
    public let emendasEmpenhadas: Dinheiro?

    public init(ano: Int?, presencaPct: Int?, projetosApresentados: Int?, cota: Dinheiro?, emendasEmpenhadas: Dinheiro?) {
        self.ano = ano
        self.presencaPct = presencaPct
        self.projetosApresentados = projetosApresentados
        self.cota = cota
        self.emendasEmpenhadas = emendasEmpenhadas
    }
}

/// Patrimônio declarado ao TSE num ano de eleição.
public struct Patrimonio: Sendable, Hashable {
    public let ano: Int
    public let valor: Dinheiro

    public init(ano: Int, valor: Dinheiro) {
        self.ano = ano
        self.valor = valor
    }
}

/// Dados brutos do mandato (aba "Em números" do Perfil).
/// Campo `nil` = o servidor ainda não tem o dado (D-39): a tela esconde o item. Nunca vira zero.
public struct NumerosMandato: Sendable, Hashable {
    /// Até os 20 últimos dias com sessão, do mais antigo para o mais recente (D-46; `true` = presente).
    public let presencaUltimas: [Bool]?
    public let cota: Dinheiro?
    public let emendasPagas: Dinheiro?
    public let emendasEmpenhadas: Dinheiro?
    public let patrimonioTSE: Patrimonio?
    public let votouComPartidoPct: Int?
    public let fontes: [String]

    public init(
        presencaUltimas: [Bool]?,
        cota: Dinheiro?,
        emendasPagas: Dinheiro?,
        emendasEmpenhadas: Dinheiro?,
        patrimonioTSE: Patrimonio?,
        votouComPartidoPct: Int?,
        fontes: [String]
    ) {
        self.presencaUltimas = presencaUltimas
        self.cota = cota
        self.emendasPagas = emendasPagas
        self.emendasEmpenhadas = emendasEmpenhadas
        self.patrimonioTSE = patrimonioTSE
        self.votouComPartidoPct = votouComPartidoPct
        self.fontes = fontes
    }
}

/// Perfil completo de um parlamentar.
public struct Pessoa: Sendable, Hashable, Identifiable {
    public typealias ID = Identificador<Pessoa>

    public let id: ID
    public let nome: String
    public let cargo: Cargo
    public let partido: String
    public let uf: String
    public let iniciais: String
    public let emExercicio: Bool
    public let mandato: Mandato
    /// `nil` = o servidor ainda não tem nenhum destes números (D-39).
    public let resumo: ResumoMandato?
    public let numeros: NumerosMandato?
    public let atualizadoEm: Date

    public init(
        id: ID, nome: String, cargo: Cargo, partido: String, uf: String, iniciais: String,
        emExercicio: Bool, mandato: Mandato, resumo: ResumoMandato?, numeros: NumerosMandato?, atualizadoEm: Date
    ) {
        self.id = id
        self.nome = nome
        self.cargo = cargo
        self.partido = partido
        self.uf = uf
        self.iniciais = iniciais
        self.emExercicio = emExercicio
        self.mandato = mandato
        self.resumo = resumo
        self.numeros = numeros
        self.atualizadoEm = atualizadoEm
    }

    /// A mesma pessoa no formato de lista (o que se guarda ao seguir).
    public var resumida: PessoaResumo {
        PessoaResumo(id: id, nome: nome, cargo: cargo, partido: partido, uf: uf, iniciais: iniciais)
    }
}

/// Valor em dinheiro, sempre em centavos (inteiro), como no contrato.
public struct Dinheiro: Sendable, Hashable, Comparable {
    public let centavos: Int

    public init(centavos: Int) {
        self.centavos = centavos
    }

    public var reais: Decimal { Decimal(centavos) / 100 }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.centavos < rhs.centavos }
}

/// Item da linha do tempo de um parlamentar. Polimórfico: um `tipo` e uma lista de `blocos`.
public struct Post: Sendable, Hashable, Identifiable {
    public typealias ID = Identificador<Post>

    /// Tipo do post. Tipo que o app não conhece vira `.desconhecido` (card genérico, o app não quebra).
    public enum Tipo: Sendable, Hashable {
        case apresentou
        case votou
        case gastou
        case discursou
        case desconhecido(String)

        public init(rawValue: String) {
            switch rawValue {
            case "apresentou": self = .apresentou
            case "votou": self = .votou
            case "gastou": self = .gastou
            case "discursou": self = .discursou
            default: self = .desconhecido(rawValue)
            }
        }

        /// Valor do contrato (o mesmo que chegou, inclusive para tipo desconhecido).
        public var rawValue: String {
            switch self {
            case .apresentou: "apresentou"
            case .votou: "votou"
            case .gastou: "gastou"
            case .discursou: "discursou"
            case .desconhecido(let valor): valor
            }
        }
    }

    /// Bloco de conteúdo do post. Bloco desconhecido é descartado no mapeamento.
    public enum Bloco: Sendable, Hashable {
        case placar(sim: Int, nao: Int, abstencao: Int)
        case valorDestaque(Dinheiro, rotulo: String)
        case fonte(texto: String, url: URL?)
    }

    public let id: ID
    public let tipo: Tipo
    public let pessoaID: Pessoa.ID
    public let publicadoEm: Date
    public let titulo: String
    public let corpo: String
    public let blocos: [Bloco]
    public let temExplicacao: Bool

    public init(
        id: ID, tipo: Tipo, pessoaID: Pessoa.ID, publicadoEm: Date,
        titulo: String, corpo: String, blocos: [Bloco], temExplicacao: Bool
    ) {
        self.id = id
        self.tipo = tipo
        self.pessoaID = pessoaID
        self.publicadoEm = publicadoEm
        self.titulo = titulo
        self.corpo = corpo
        self.blocos = blocos
        self.temExplicacao = temExplicacao
    }
}

/// Uma página de uma lista paginada por cursor. `proximoCursor == nil` = fim da lista.
public struct Pagina<Item: Sendable>: Sendable {
    public let itens: [Item]
    public let proximoCursor: String?

    public init(itens: [Item], proximoCursor: String?) {
        self.itens = itens
        self.proximoCursor = proximoCursor
    }

    public var ehUltima: Bool { proximoCursor == nil }
}

extension Pagina: Equatable where Item: Equatable {}
extension Pagina: Hashable where Item: Hashable {}

/// Página de posts de uma pessoa (`GET /v1/pessoas/{id}/posts`).
public typealias PaginaPosts = Pagina<Post>

/// Tema de política pública (aba Entenda).
public struct Tema: Sendable, Hashable, Identifiable {
    public typealias ID = Identificador<Tema>

    public let id: ID
    public let nome: String

    public init(id: ID, nome: String) {
        self.id = id
        self.nome = nome
    }
}
