import APIClient
import Database
import Domain
import Foundation

// Mapeamento da seção Dinheiro: DTO (APIClient) → entidade (Domain) e DTO ↔ registro (Database).

extension DinheiroDaPessoa {
    /// Mês fora do formato `AAAA-MM` é pulado (o gráfico não tem onde pôr). Os meses ficam em ordem
    /// cronológica mesmo que o servidor mande fora de ordem. `casa` desconhecida → Câmara.
    public init(dto: DinheiroDTO) {
        let meses = dto.cota.meses.compactMap { mes -> MesCota? in
            guard let anoMes = AnoMes(texto: mes.mes) else { return nil }
            return MesCota(mes: anoMes, valor: Dinheiro(centavos: mes.centavos), maiorItem: mes.maiorItem, nota: mes.nota)
        }
        .sorted { $0.mes < $1.mes }
        self.init(
            pessoaID: .init(dto.pessoaId),
            ano: dto.ano,
            casa: Casa(texto: dto.casa),
            cota: Cota(
                total: Dinheiro(centavos: dto.cota.totalCentavos),
                mediaMensal: Dinheiro(centavos: dto.cota.mediaMensalCentavos),
                meses: meses,
                categorias: dto.cota.categorias.map {
                    CategoriaGasto(id: $0.id, nome: $0.nome, valor: Dinheiro(centavos: $0.centavos))
                },
                fornecedores: dto.cota.fornecedores.map {
                    Fornecedor(id: $0.id, nome: $0.nome, categoria: $0.categoria, notas: $0.notas, valor: Dinheiro(centavos: $0.centavos))
                },
                notasTotal: dto.cota.notasTotal,
                notasURL: dto.cota.notasUrl.flatMap(URL.init(string:))
            ),
            emendas: Emendas(
                indicadas: Dinheiro(centavos: dto.emendas.indicadasCentavos),
                pagas: Dinheiro(centavos: dto.emendas.pagasCentavos),
                pagoPct: dto.emendas.pagoPct,
                porMunicipio: dto.emendas.porMunicipio.map {
                    EmendaMunicipio(ibge: $0.ibge, municipio: $0.municipio, area: $0.area, pagas: Dinheiro(centavos: $0.pagasCentavos))
                },
                outros: dto.emendas.outros.map {
                    OutrosMunicipios(municipios: $0.municipios, pagas: Dinheiro(centavos: $0.pagasCentavos))
                }
            ),
            patrimonio: PatrimonioDeclarado(
                declaracoes: dto.patrimonio.declaracoes
                    .map { DeclaracaoBens(eleicao: $0.eleicao, valor: Dinheiro(centavos: $0.centavos)) }
                    .sorted { $0.eleicao < $1.eleicao },
                variacaoPct: dto.patrimonio.variacaoPct
            ),
            fontes: dto.fontes.map {
                FonteDado(cobre: $0.cobre, nome: $0.nome, frequencia: .init(texto: $0.frequencia), atualizadoEm: $0.atualizadoEm)
            },
            atualizadoEm: dto.atualizadoEm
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
