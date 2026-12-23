import Foundation

// Seção "Dinheiro" do Perfil (`GET /v1/pessoas/{id}/dinheiro`, contrato `telas/02-dinheiro.md`).
//
// O contrato chama a entidade de `Dinheiro` e o bloco do TSE de `Patrimonio`, mas os dois nomes já existem no
// Domain (nas duas plataformas): `Dinheiro` é o valor em centavos e `Patrimonio` é o patrimônio do "Em números".
// Por isso a entidade é `DinheiroDaPessoa` e o bloco do TSE é `PatrimonioDeclarado`; o resto tem os nomes do
// contrato (`Cota`, `MesCota`, `CategoriaGasto`, `Fornecedor`, `Emendas`, `EmendaDestino`, `DeclaracaoBens`,
// `FonteDado`, `AnoMes`).

/// Casa legislativa (muda textos: "na Câmara"/"no Senado", "deputados"/"senadores").
/// Valor desconhecido → textos da Câmara.
public enum Casa: String, Sendable, Hashable, CaseIterable {
    case camara
    case senado

    public init(texto: String) {
        self = Casa(rawValue: texto) ?? .camara
    }
}

/// Ano e mês (`AAAA-MM` no contrato), comparável em ordem cronológica.
public struct AnoMes: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let ano: Int
    /// 1 = janeiro.
    public let mes: Int

    public init(ano: Int, mes: Int) {
        self.ano = ano
        self.mes = mes
    }

    /// Lê `AAAA-MM`; qualquer outra coisa (mês fora de 1...12, texto) vira `nil`.
    public init?(texto: String) {
        let partes = texto.split(separator: "-", omittingEmptySubsequences: false)
        guard partes.count == 2, partes[0].count == 4, partes[1].count == 2,
              let ano = Int(partes[0]), let mes = Int(partes[1]), (1...12).contains(mes)
        else { return nil }
        self.init(ano: ano, mes: mes)
    }

    /// `AAAA-MM` (o mesmo do contrato; usado no testID e no analytics).
    public var texto: String {
        String(format: "%04d-%02d", ano, mes)
    }

    public var description: String { texto }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.ano, lhs.mes) < (rhs.ano, rhs.mes)
    }
}

/// Um mês da cota parlamentar.
public struct MesCota: Sendable, Hashable, Identifiable {
    public let mes: AnoMes
    public let valor: Dinheiro
    /// Texto pronto do servidor ("Passagens aéreas"); pode faltar.
    public let maiorItem: String?
    /// Texto pronto do servidor ("Notas de outubro ainda podem chegar nos próximos meses."); pode faltar.
    public let nota: String?

    public var id: AnoMes { mes }

    public init(mes: AnoMes, valor: Dinheiro, maiorItem: String?, nota: String?) {
        self.mes = mes
        self.valor = valor
        self.maiorItem = maiorItem
        self.nota = nota
    }
}

/// Categoria de gasto da cota. `id` é opaco: id desconhecido mostra o `nome` igual.
public struct CategoriaGasto: Sendable, Hashable, Identifiable {
    public let id: String
    public let nome: String
    public let valor: Dinheiro

    public init(id: String, nome: String, valor: Dinheiro) {
        self.id = id
        self.nome = nome
        self.valor = valor
    }
}

/// Quem mais recebeu da cota.
public struct Fornecedor: Sendable, Hashable, Identifiable {
    public let id: String
    public let nome: String
    public let categoria: String
    public let notas: Int
    public let valor: Dinheiro
    /// Só em pessoa física, texto como a fonte publicou (D-42). Só para a tela: nunca em analytics nem log.
    public let cpf: String?

    public init(id: String, nome: String, categoria: String, notas: Int, valor: Dinheiro, cpf: String? = nil) {
        self.id = id
        self.nome = nome
        self.categoria = categoria
        self.notas = notas
        self.valor = valor
        self.cpf = cpf
    }
}

/// Cota parlamentar do ano.
public struct Cota: Sendable, Hashable {
    public let total: Dinheiro
    public let mediaMensal: Dinheiro
    /// Em ordem cronológica, só meses com dado.
    public let meses: [MesCota]
    /// Do maior para o menor, `outros` por último.
    public let categorias: [CategoriaGasto]
    /// Até 3, do maior para o menor.
    public let fornecedores: [Fornecedor]
    public let notasTotal: Int
    /// Lista de notas no site da casa (`nil` = o link some).
    public let notasURL: URL?

    public init(
        total: Dinheiro, mediaMensal: Dinheiro, meses: [MesCota], categorias: [CategoriaGasto],
        fornecedores: [Fornecedor], notasTotal: Int, notasURL: URL?
    ) {
        self.total = total
        self.mediaMensal = mediaMensal
        self.meses = meses
        self.categorias = categorias
        self.fornecedores = fornecedores
        self.notasTotal = notasTotal
        self.notasURL = notasURL
    }

    /// Bloco vazio: nenhum mês com gasto.
    public var vazia: Bool { meses.isEmpty }

    public func mes(_ anoMes: AnoMes) -> MesCota? {
        meses.first { $0.mes == anoMes }
    }
}

/// Valor pago de emendas num destino: par estado + área (D-47). O mesmo estado pode se repetir, então a
/// identidade é a posição na lista, nunca `uf` nem `nome`.
public struct EmendaDestino: Sendable, Hashable {
    /// `nil` quando o destino não é um estado ("Vários estados", "Nacional", "Exterior").
    public let uf: String?
    public let nome: String
    public let area: String
    public let pagas: Dinheiro

    public init(uf: String?, nome: String, area: String, pagas: Dinheiro) {
        self.uf = uf
        self.nome = nome
        self.area = area
        self.pagas = pagas
    }
}

/// Resto dos destinos ("Outros 2 destinos").
public struct OutrosDestinos: Sendable, Hashable {
    public let destinos: Int
    public let pagas: Dinheiro

    public init(destinos: Int, pagas: Dinheiro) {
        self.destinos = destinos
        self.pagas = pagas
    }
}

/// Emendas do ano: empenhado × pago.
public struct Emendas: Sendable, Hashable {
    public let empenhadas: Dinheiro
    public let pagas: Dinheiro
    /// Calculado pelo servidor (inteiro, meio para cima).
    public let pagoPct: Int
    /// Até 3, do maior pago para o menor.
    public let porDestino: [EmendaDestino]
    public let outros: OutrosDestinos?
    /// Texto pronto do servidor (emenda reindicada); pode faltar.
    public let nota: String?

    public init(
        empenhadas: Dinheiro, pagas: Dinheiro, pagoPct: Int, porDestino: [EmendaDestino], outros: OutrosDestinos?, nota: String? = nil
    ) {
        self.empenhadas = empenhadas
        self.pagas = pagas
        self.pagoPct = pagoPct
        self.porDestino = porDestino
        self.outros = outros
        self.nota = nota
    }

    /// Bloco vazio: nada empenhado.
    public var vazia: Bool { empenhadas.centavos == 0 }
}

/// Bens declarados ao TSE numa eleição.
public struct DeclaracaoBens: Sendable, Hashable, Identifiable {
    public let eleicao: Int
    public let valor: Dinheiro

    public var id: Int { eleicao }

    public init(eleicao: Int, valor: Dinheiro) {
        self.eleicao = eleicao
        self.valor = valor
    }
}

/// Patrimônio declarado ao TSE (até as 2 últimas eleições). Sempre "declarado", nunca "atual".
/// (`Patrimonio` do contrato; o nome já é do patrimônio do "Em números".)
public struct PatrimonioDeclarado: Sendable, Hashable {
    /// Em ordem de eleição.
    public let declaracoes: [DeclaracaoBens]
    /// Calculado pelo servidor; `nil` com menos de 2 declarações.
    public let variacaoPct: Int?

    public init(declaracoes: [DeclaracaoBens], variacaoPct: Int?) {
        self.declaracoes = declaracoes
        self.variacaoPct = variacaoPct
    }

    public var vazio: Bool { declaracoes.isEmpty }
}

/// De onde vem cada bloco e com que frequência a fonte atualiza.
public struct FonteDado: Sendable, Hashable {
    public enum Frequencia: Sendable, Hashable {
        case diaria
        case semanal
        case porEleicao
        /// Valor fora do contrato: mostra só o nome da fonte.
        case desconhecida(String)

        public init(texto: String) {
            switch texto {
            case "diaria": self = .diaria
            case "semanal": self = .semanal
            case "por_eleicao": self = .porEleicao
            default: self = .desconhecida(texto)
            }
        }
    }

    /// O que a fonte cobre ("cota", "emendas", "patrimonio"; texto do contrato).
    public let cobre: String
    public let nome: String
    public let frequencia: Frequencia
    public let atualizadoEm: Date

    public init(cobre: String, nome: String, frequencia: Frequencia, atualizadoEm: Date) {
        self.cobre = cobre
        self.nome = nome
        self.frequencia = frequencia
        self.atualizadoEm = atualizadoEm
    }
}

/// Seção Dinheiro de uma pessoa no ano corrente do mandato (`Dinheiro` do contrato).
///
/// Bloco `nil` = o servidor ainda não tem o dado e o bloco some da tela (D-41); bloco presente e vazio
/// (`vazia`/`vazio`) mostra o texto de vazio.
public struct DinheiroDaPessoa: Sendable, Hashable {
    public let pessoaID: Pessoa.ID
    public let ano: Int
    public let casa: Casa
    public let cota: Cota?
    public let emendas: Emendas?
    public let patrimonio: PatrimonioDeclarado?
    public let fontes: [FonteDado]
    public let atualizadoEm: Date

    public init(
        pessoaID: Pessoa.ID, ano: Int, casa: Casa, cota: Cota?, emendas: Emendas?,
        patrimonio: PatrimonioDeclarado?, fontes: [FonteDado], atualizadoEm: Date
    ) {
        self.pessoaID = pessoaID
        self.ano = ano
        self.casa = casa
        self.cota = cota
        self.emendas = emendas
        self.patrimonio = patrimonio
        self.fontes = fontes
        self.atualizadoEm = atualizadoEm
    }

    /// Estado vazio da seção: nenhum bloco com dado, seja por estar ausente ou por estar vazio (D-41).
    public var vazio: Bool {
        (cota?.vazia ?? true) && (emendas?.vazia ?? true) && (patrimonio?.vazio ?? true)
    }

    /// Fontes que cobrem bloco presente (D-41). `cobre` fora do contrato passa.
    public var fontesDosBlocos: [FonteDado] {
        fontes.filter { fonte in
            switch fonte.cobre {
            case "cota": cota != nil
            case "emendas": emendas != nil
            case "patrimonio": patrimonio != nil
            default: true
            }
        }
    }
}
