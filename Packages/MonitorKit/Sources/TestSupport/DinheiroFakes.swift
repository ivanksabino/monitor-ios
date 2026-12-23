import Domain
import Foundation

// Dublês da seção Dinheiro (fictícios), no mesmo espírito do `FakePessoaRepository`.

extension ExemplosDeDominio {
    /// 19 de novembro de 2027, 6h em Brasília (`atualizado_em` das fixtures de dinheiro).
    public static let atualizacaoDinheiro = Date(timeIntervalSince1970: 1_826_614_800)

    /// Mês da cota de 2027.
    public static func mesCota(_ mes: Int, centavos: Int, maiorItem: String? = "Passagens aéreas", nota: String? = nil) -> MesCota {
        MesCota(mes: AnoMes(ano: 2027, mes: mes), valor: Dinheiro(centavos: centavos), maiorItem: maiorItem, nota: nota)
    }

    /// Dinheiro no formato da fixture `dinheiro_cam-1001` (resumido: 3 meses, 2 categorias, 1 fornecedor).
    /// Passe listas vazias para montar os blocos vazios.
    public static func dinheiro(
        _ id: Pessoa.ID = "cam-1001",
        casa: Casa = .camara,
        meses: [MesCota]? = nil,
        fornecedores: [Fornecedor] = [
            Fornecedor(id: "forn-cam-1001-01", nome: "Agência Voa Mais Ltda", categoria: "Passagens", notas: 31, valor: Dinheiro(centavos: 2_970_257)),
        ],
        emendasEmpenhadas: Int = 840_000_000,
        notaEmendas: String? = nil,
        declaracoes: [DeclaracaoBens] = [
            DeclaracaoBens(eleicao: 2022, valor: Dinheiro(centavos: 98_000_000)),
            DeclaracaoBens(eleicao: 2026, valor: Dinheiro(centavos: 124_000_000)),
        ],
        variacaoPct: Int? = 27,
        notasURL: URL? = URL(string: "https://www.camara.leg.br"),
        atualizadoEm: Date = atualizacaoDinheiro
    ) -> DinheiroDaPessoa {
        let meses = meses ?? [
            mesCota(1, centavos: 610_554, maiorItem: "Escritório", nota: "Mês de recesso até 1º de fevereiro."),
            mesCota(3, centavos: 1_421_136, maiorItem: "Divulgação", nota: "Maior gasto do ano: impressão de informativo do mandato."),
            mesCota(10, centavos: 1_271_863, nota: "Notas de outubro ainda podem chegar nos próximos meses."),
        ]
        let semCota = meses.isEmpty
        return DinheiroDaPessoa(
            pessoaID: id,
            ano: 2027,
            casa: casa,
            cota: Cota(
                total: Dinheiro(centavos: semCota ? 0 : 11_234_018),
                mediaMensal: Dinheiro(centavos: semCota ? 0 : 1_123_402),
                meses: meses,
                categorias: semCota ? [] : [
                    CategoriaGasto(id: "passagens", nome: "Passagens aéreas", valor: Dinheiro(centavos: 4_811_722)),
                    CategoriaGasto(id: "pedagio_futuro", nome: "Pedágio", valor: Dinheiro(centavos: 428_912)),
                ],
                fornecedores: semCota ? [] : fornecedores,
                notasTotal: semCota ? 0 : 214,
                notasURL: semCota ? nil : notasURL
            ),
            emendas: Emendas(
                empenhadas: Dinheiro(centavos: emendasEmpenhadas),
                pagas: Dinheiro(centavos: emendasEmpenhadas == 0 ? 0 : 310_000_000),
                pagoPct: emendasEmpenhadas == 0 ? 0 : 37,
                porDestino: emendasEmpenhadas == 0 ? [] : [
                    EmendaDestino(uf: "PB", nome: "Paraíba", area: "saúde", pagas: Dinheiro(centavos: 240_000_000)),
                    EmendaDestino(uf: "PB", nome: "Paraíba", area: "educação", pagas: Dinheiro(centavos: 20_000_000)),
                    EmendaDestino(uf: nil, nome: "Vários estados", area: "assistência social", pagas: Dinheiro(centavos: 10_000_000)),
                ],
                outros: emendasEmpenhadas == 0 ? nil : OutrosDestinos(destinos: 2, pagas: Dinheiro(centavos: 40_000_000)),
                nota: notaEmendas
            ),
            patrimonio: PatrimonioDeclarado(declaracoes: declaracoes, variacaoPct: declaracoes.count < 2 ? nil : variacaoPct),
            fontes: [
                FonteDado(cobre: "cota", nome: "Câmara dos Deputados", frequencia: .diaria, atualizadoEm: atualizacaoDinheiro),
                FonteDado(cobre: "emendas", nome: "Portal da Transparência", frequencia: .semanal, atualizadoEm: atualizacaoDinheiro),
                FonteDado(cobre: "patrimonio", nome: "TSE", frequencia: .porEleicao, atualizadoEm: atualizacaoDinheiro),
            ],
            atualizadoEm: atualizadoEm
        )
    }

    /// Seção sem nenhum dado (fixture `dinheiro_cam-1001_vazio`).
    public static func dinheiroVazio(_ id: Pessoa.ID = "cam-1001") -> DinheiroDaPessoa {
        dinheiro(id, meses: [], emendasEmpenhadas: 0, declaracoes: [])
    }
}

extension DinheiroDaPessoa {
    public enum Bloco: Sendable { case cota, emendas, patrimonio }

    /// Cópia com blocos **ausentes** (D-41): o servidor ainda não tem o dado. As `fontes` ficam como estavam.
    public func sem(_ blocos: Bloco...) -> DinheiroDaPessoa {
        DinheiroDaPessoa(
            pessoaID: pessoaID, ano: ano, casa: casa,
            cota: blocos.contains(.cota) ? nil : cota,
            emendas: blocos.contains(.emendas) ? nil : emendas,
            patrimonio: blocos.contains(.patrimonio) ? nil : patrimonio,
            fontes: fontes, atualizadoEm: atualizadoEm
        )
    }
}

/// `DinheiroRepository` em memória: `salvo` é o cache; `respostas` respondem as revalidações em ordem
/// (a última se repete). `segurarProxima(em:)` faz a próxima revalidação esperar um `Portao`.
public actor FakeDinheiroRepository: DinheiroRepository {
    public var salvo: DinheiroDaPessoa?
    private var respostas: [Result<DinheiroDaPessoa, AppError>]
    public private(set) var politicas: [PoliticaRede] = []
    public private(set) var leiturasDoCache = 0
    private var portoes: [Portao] = []

    public init(salvo: DinheiroDaPessoa? = nil, rede: Result<DinheiroDaPessoa, AppError> = .success(ExemplosDeDominio.dinheiro())) {
        self.salvo = salvo
        respostas = [rede]
    }

    /// Próximas respostas da rede, em ordem (a última se repete).
    public func responder(_ respostas: [Result<DinheiroDaPessoa, AppError>]) {
        self.respostas = respostas
    }

    public func segurarProxima(em portao: Portao) {
        portoes.append(portao)
    }

    public func dinheiroSalvo(_ id: Pessoa.ID) async -> DinheiroDaPessoa? {
        leiturasDoCache += 1
        return salvo
    }

    public func revalidarDinheiro(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> DinheiroDaPessoa {
        politicas.append(politica)
        if !portoes.isEmpty {
            let portao = portoes.removeFirst()
            await portao.esperar()
        }
        let resposta = respostas.count > 1 ? respostas.removeFirst() : respostas[0]
        let dinheiro = try resposta.get()
        salvo = dinheiro
        return dinheiro
    }

    public nonisolated func observarDinheiro(_ id: Pessoa.ID) -> AsyncStream<DinheiroDaPessoa?> { AsyncStream { $0.finish() } }
}
