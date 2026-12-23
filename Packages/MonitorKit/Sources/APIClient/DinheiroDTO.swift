import Foundation

/// `GET /v1/pessoas/{id}/dinheiro` (seção Dinheiro do Perfil), no formato exato do `api.md`.
///
/// Decodificação tolerante: campo desconhecido é ignorado; `nota`, `maior_item`, `notas_url`, `outros` e
/// `variacao_pct` podem ser `null`; `cota`, `emendas` e `patrimonio` ausentes ou `null` = o servidor ainda não tem
/// o bloco (D-41), diferente do bloco vazio (listas vazias e totais 0); item malformado de uma lista é pulado (a seção não quebra por um item).
/// `Codable` porque o Data guarda o JSON no cache (coluna `json` da tabela `dinheiro`).
public struct DinheiroDTO: Codable, Sendable, Hashable {
    public struct MesDTO: Codable, Sendable, Hashable {
        public let mes: String
        public let centavos: Int
        public let maiorItem: String?
        public let nota: String?

        public init(mes: String, centavos: Int, maiorItem: String?, nota: String?) {
            self.mes = mes
            self.centavos = centavos
            self.maiorItem = maiorItem
            self.nota = nota
        }
    }

    public struct CategoriaDTO: Codable, Sendable, Hashable {
        public let id: String
        public let nome: String
        public let centavos: Int
    }

    public struct FornecedorDTO: Codable, Sendable, Hashable {
        public let id: String
        public let nome: String
        public let categoria: String
        public let notas: Int
        public let centavos: Int
        /// Só em pessoa física, como a fonte publicou (D-42). Nunca vai para analytics nem log.
        public let cpf: String?
    }

    public struct CotaDTO: Codable, Sendable, Hashable {
        public let totalCentavos: Int
        public let mediaMensalCentavos: Int
        public let meses: [MesDTO]
        public let categorias: [CategoriaDTO]
        public let fornecedores: [FornecedorDTO]
        public let notasTotal: Int
        public let notasUrl: String?

        private enum CodingKeys: String, CodingKey {
            case totalCentavos, mediaMensalCentavos, meses, categorias, fornecedores, notasTotal, notasUrl
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            totalCentavos = try container.decode(Int.self, forKey: .totalCentavos)
            mediaMensalCentavos = try container.decodeIfPresent(Int.self, forKey: .mediaMensalCentavos) ?? 0
            meses = try container.decodeListaTolerante(MesDTO.self, forKey: .meses)
            categorias = try container.decodeListaTolerante(CategoriaDTO.self, forKey: .categorias)
            fornecedores = try container.decodeListaTolerante(FornecedorDTO.self, forKey: .fornecedores)
            notasTotal = try container.decodeIfPresent(Int.self, forKey: .notasTotal) ?? 0
            notasUrl = try container.decodeIfPresent(String.self, forKey: .notasUrl)
        }
    }

    /// Par estado + área: a mesma `uf` pode vir em mais de um item (D-47).
    public struct DestinoDTO: Codable, Sendable, Hashable {
        /// `null` quando o destino não é um estado ("Vários estados").
        public let uf: String?
        public let nome: String
        public let area: String
        public let pagasCentavos: Int
    }

    public struct OutrosDTO: Codable, Sendable, Hashable {
        public let destinos: Int
        public let pagasCentavos: Int
    }

    public struct EmendasDTO: Codable, Sendable, Hashable {
        public let empenhadasCentavos: Int
        public let pagasCentavos: Int
        public let pagoPct: Int
        public let porDestino: [DestinoDTO]
        public let outros: OutrosDTO?
        public let nota: String?

        private enum CodingKeys: String, CodingKey {
            case empenhadasCentavos, pagasCentavos, pagoPct, porDestino, outros, nota
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            empenhadasCentavos = try container.decode(Int.self, forKey: .empenhadasCentavos)
            pagasCentavos = try container.decode(Int.self, forKey: .pagasCentavos)
            pagoPct = try container.decodeIfPresent(Int.self, forKey: .pagoPct) ?? 0
            porDestino = try container.decodeListaTolerante(DestinoDTO.self, forKey: .porDestino)
            outros = try? container.decodeIfPresent(OutrosDTO.self, forKey: .outros)
            nota = try container.decodeIfPresent(String.self, forKey: .nota)
        }
    }

    public struct DeclaracaoDTO: Codable, Sendable, Hashable {
        public let eleicao: Int
        public let centavos: Int
    }

    public struct PatrimonioDTO: Codable, Sendable, Hashable {
        public let declaracoes: [DeclaracaoDTO]
        public let variacaoPct: Int?

        private enum CodingKeys: String, CodingKey {
            case declaracoes, variacaoPct
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            declaracoes = try container.decodeListaTolerante(DeclaracaoDTO.self, forKey: .declaracoes)
            variacaoPct = try container.decodeIfPresent(Int.self, forKey: .variacaoPct)
        }
    }

    public struct FonteDTO: Codable, Sendable, Hashable {
        public let cobre: String
        public let nome: String
        public let frequencia: String
        public let atualizadoEm: Date
    }

    public let pessoaId: String
    public let ano: Int
    public let casa: String
    public let cota: CotaDTO?
    public let emendas: EmendasDTO?
    public let patrimonio: PatrimonioDTO?
    public let fontes: [FonteDTO]
    public let atualizadoEm: Date

    private enum CodingKeys: String, CodingKey {
        case pessoaId, ano, casa, cota, emendas, patrimonio, fontes, atualizadoEm
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pessoaId = try container.decode(String.self, forKey: .pessoaId)
        ano = try container.decode(Int.self, forKey: .ano)
        casa = try container.decodeIfPresent(String.self, forKey: .casa) ?? ""
        cota = try container.decodeIfPresent(CotaDTO.self, forKey: .cota)
        emendas = try container.decodeIfPresent(EmendasDTO.self, forKey: .emendas)
        patrimonio = try container.decodeIfPresent(PatrimonioDTO.self, forKey: .patrimonio)
        fontes = try container.decodeListaTolerante(FonteDTO.self, forKey: .fontes)
        atualizadoEm = try container.decode(Date.self, forKey: .atualizadoEm)
    }
}

extension KeyedDecodingContainer {
    /// Lista que pula item malformado; ausente ou `null` vira lista vazia.
    func decodeListaTolerante<Item: Decodable>(_ tipo: Item.Type, forKey key: Key) throws -> [Item] {
        guard let lidos = try decodeIfPresent([ItemTolerante<Item>].self, forKey: key) else { return [] }
        return lidos.compactMap(\.valor)
    }
}

/// Decodifica um elemento sem derrubar o array em volta.
struct ItemTolerante<Valor: Decodable>: Decodable {
    let valor: Valor?

    init(from decoder: any Decoder) throws {
        valor = try? Valor(from: decoder)
    }
}
