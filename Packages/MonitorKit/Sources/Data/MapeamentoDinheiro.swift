import APIClient
import Database
import Domain
import Foundation

// Mapeamento da seção Dinheiro: DTO (APIClient) → entidade (Domain) e DTO ↔ registro (Database).

extension DinheiroDaPessoa {
    /// Mês fora do formato `AAAA-MM` é pulado (o gráfico não tem onde pôr). Os meses ficam em ordem
    /// cronológica mesmo que o servidor mande fora de ordem. `casa` desconhecida → Câmara.
    /// Bloco ausente continua ausente (`nil`, D-41): nunca vira bloco vazio nem zero.
    public init(dto: DinheiroDTO) {
        self.init(
            pessoaID: .init(dto.pessoaId),
            ano: dto.ano,
            casa: Casa(texto: dto.casa),
            cota: dto.cota.map(Cota.init(dto:)),
            emendas: dto.emendas.map(Emendas.init(dto:)),
            patrimonio: dto.patrimonio.map(PatrimonioDeclarado.init(dto:)),
            fontes: dto.fontes.map {
                FonteDado(cobre: $0.cobre, nome: $0.nome, frequencia: .init(texto: $0.frequencia), atualizadoEm: $0.atualizadoEm)
            },
            atualizadoEm: dto.atualizadoEm
        )
    }
}

extension Cota {
    init(dto: DinheiroDTO.CotaDTO) {
        self.init(
            total: Dinheiro(centavos: dto.totalCentavos),
            mediaMensal: Dinheiro(centavos: dto.mediaMensalCentavos),
            meses: dto.meses.compactMap { mes -> MesCota? in
                guard let anoMes = AnoMes(texto: mes.mes) else { return nil }
                return MesCota(mes: anoMes, valor: Dinheiro(centavos: mes.centavos), maiorItem: mes.maiorItem, nota: mes.nota)
            }
            .sorted { $0.mes < $1.mes },
            categorias: dto.categorias.map {
                CategoriaGasto(id: $0.id, nome: $0.nome, valor: Dinheiro(centavos: $0.centavos))
            },
            fornecedores: dto.fornecedores.map(Fornecedor.init(dto:)),
            notasTotal: dto.notasTotal,
            notasURL: dto.notasUrl.flatMap(URL.init(string:))
        )
    }
}

extension Fornecedor {
    /// CPF como a fonte publicou (D-42); em branco conta como ausente.
    init(dto: DinheiroDTO.FornecedorDTO) {
        let cpf = dto.cpf?.trimmingCharacters(in: .whitespaces)
        self.init(
            id: dto.id, nome: dto.nome, categoria: dto.categoria, notas: dto.notas,
            valor: Dinheiro(centavos: dto.centavos), cpf: cpf?.isEmpty == false ? cpf : nil
        )
    }
}

extension Emendas {
    /// Nota em branco conta como ausente.
    init(dto: DinheiroDTO.EmendasDTO) {
        let nota = dto.nota?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            empenhadas: Dinheiro(centavos: dto.empenhadasCentavos),
            pagas: Dinheiro(centavos: dto.pagasCentavos),
            pagoPct: dto.pagoPct,
            porDestino: dto.porDestino.map {
                EmendaDestino(uf: $0.uf, nome: $0.nome, area: $0.area, pagas: Dinheiro(centavos: $0.pagasCentavos))
            },
            outros: dto.outros.map {
                OutrosDestinos(destinos: $0.destinos, pagas: Dinheiro(centavos: $0.pagasCentavos))
            },
            nota: nota?.isEmpty == false ? nota : nil
        )
    }
}

extension PatrimonioDeclarado {
    init(dto: DinheiroDTO.PatrimonioDTO) {
        self.init(
            declaracoes: dto.declaracoes
                .map { DeclaracaoBens(eleicao: $0.eleicao, valor: Dinheiro(centavos: $0.centavos)) }
                .sorted { $0.eleicao < $1.eleicao },
            variacaoPct: dto.variacaoPct
        )
    }
}

extension DinheiroRecord {
    init(dto: DinheiroDTO) throws(AppError) {
        self.init(pessoaId: dto.pessoaId, ano: dto.ano, json: try CacheJSON.encode(dto), atualizadoEm: dto.atualizadoEm)
    }

    func dinheiro() throws(AppError) -> DinheiroDaPessoa {
        DinheiroDaPessoa(dto: try CacheJSON.decode(DinheiroDTO.self, from: json))
    }
}
