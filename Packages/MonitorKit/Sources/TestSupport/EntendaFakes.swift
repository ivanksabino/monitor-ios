import Domain
import Foundation

// Dublês da aba Entenda (conteúdo fictício, no formato do `entenda.json`).

extension ExemplosDeDominio {
    /// Card de um poder com os quatro blocos do contrato (mais os `extras`, ex.: um bloco de tipo desconhecido).
    public static func poder(
        _ poder: Poder, nome: String, existe: Bool = true, extras: [BlocoPoder] = [], link: LinkPoder? = nil
    ) -> ConteudoPoder {
        ConteudoPoder(
            poder: poder,
            nome: nome,
            quem: existe ? "Quem compõe \(nome)" : "",
            existe: existe,
            blocos: [
                BlocoPoder(tipo: .faz, texto: "\(nome) faz isto."),
                BlocoPoder(tipo: .naoFaz, texto: "\(nome) não faz aquilo."),
                BlocoPoder(tipo: .deve, texto: "\(nome) deve prestar contas."),
                BlocoPoder(tipo: .vocePode, texto: "Você pode cobrar \(nome)."),
            ] + extras,
            link: link
        )
    }

    /// Entenda com as três esferas (estadual com `onde` nulo, Judiciário municipal "não existe") e 3 leituras.
    public static func entenda(extrasNoExecutivoFederal: [BlocoPoder] = [], linkLegislativoFederal: LinkPoder? = LinkPoder(destino: .explorar, texto: "Ver a bancada do seu estado")) -> Entenda {
        Entenda(
            esferas: [
                ConteudoEsfera(
                    esfera: .federal, onde: "Brasil", nota: "É o nível que o Monitor acompanha: Câmara e Senado.",
                    poderes: [
                        poder(.executivo, nome: "Presidência da República", extras: extrasNoExecutivoFederal),
                        poder(.legislativo, nome: "Congresso Nacional", link: linkLegislativoFederal),
                        poder(.judiciario, nome: "STF, STJ e Justiça Federal"),
                    ],
                    mito: Mito(pergunta: "Deputado federal traz dinheiro para a cidade?", resposta: "Em parte.")
                ),
                ConteudoEsfera(
                    esfera: .estadual, onde: nil, nota: "Aqui é para entender e saber onde cobrar.",
                    poderes: [
                        poder(.executivo, nome: "Governo do estado"),
                        poder(.legislativo, nome: "Assembleia Legislativa"),
                        poder(.judiciario, nome: "Tribunal de Justiça"),
                    ],
                    mito: Mito(pergunta: "A polícia que patrulha a rua é federal?", resposta: "Não.")
                ),
                ConteudoEsfera(
                    esfera: .municipal, onde: "Sua cidade", nota: "Aqui é para entender e saber onde cobrar.",
                    poderes: [
                        poder(.executivo, nome: "Prefeitura"),
                        poder(.legislativo, nome: "Câmara Municipal"),
                        poder(.judiciario, nome: "Não existe Judiciário municipal", existe: false),
                    ],
                    mito: Mito(pergunta: "Vereador pode tapar o buraco da minha rua?", resposta: "Não diretamente.")
                ),
            ],
            leituras: [
                LeituraResumo(id: "direitos-e-deveres", titulo: "Seus direitos e deveres como cidadão"),
                LeituraResumo(id: "lei-de-acesso", titulo: "Como pedir informação pública (Lei de Acesso)"),
                LeituraResumo(id: "quem-resolve", titulo: "Quem resolve? Do buraco na rua ao INSS"),
            ],
            atualizadoEm: dataBase
        )
    }

    /// Leitura com uma seção, um item e uma fonte.
    public static func leitura(_ id: String = "lei-de-acesso", titulo: String = "Como pedir informação pública") -> Leitura {
        Leitura(
            id: id, titulo: titulo, atualizadoEm: dataBase,
            blocos: [.titulo("Quem pode pedir"), .item("Qualquer pessoa.")],
            fontes: [Leitura.Fonte(texto: "Constituição Federal", url: URL(string: "https://www.planalto.gov.br"))]
        )
    }
}

/// `EntendaRepository` em memória. `salvo`/`leiturasSalvas` são o cache; `rede` decide a resposta do Entenda
/// (padrão: `ExemplosDeDominio.entenda()`), `redeLeituras[id]` a de cada leitura (padrão: `leitura(id)`).
/// Com `portao`, cada chamada de rede espera o teste abrir.
public actor FakeEntendaRepository: EntendaRepository {
    public private(set) var chamadas: [PoliticaRede] = []
    public private(set) var chamadasLeitura: [String] = []
    private var salvo: Entenda?
    private var rede: Result<Entenda, AppError>
    private var leiturasSalvas: [String: Leitura]
    private var redeLeituras: [String: Result<Leitura, AppError>]
    private var portao: Portao?

    public init(
        salvo: Entenda? = nil,
        rede: Result<Entenda, AppError> = .success(ExemplosDeDominio.entenda()),
        leiturasSalvas: [Leitura] = [],
        redeLeituras: [String: Result<Leitura, AppError>] = [:]
    ) {
        self.salvo = salvo
        self.rede = rede
        self.leiturasSalvas = Dictionary(leiturasSalvas.map { ($0.id, $0) }, uniquingKeysWith: { _, ultimo in ultimo })
        self.redeLeituras = redeLeituras
    }

    public func responder(_ resultado: Result<Entenda, AppError>) {
        rede = resultado
    }

    public func responderLeitura(_ id: String, _ resultado: Result<Leitura, AppError>) {
        redeLeituras[id] = resultado
    }

    public func segurarProximas(em portao: Portao?) {
        self.portao = portao
    }

    public func entendaSalvo() async -> Entenda? { salvo }

    public func buscarEntenda(politica: PoliticaRede) async throws -> Entenda {
        chamadas.append(politica)
        if let portao { await portao.esperar() }
        try Task.checkCancellation()
        let entenda = try rede.get()
        salvo = entenda
        return entenda
    }

    public func leituraSalva(_ id: String) async -> Leitura? { leiturasSalvas[id] }

    public func buscarLeitura(_ id: String, politica: PoliticaRede) async throws -> Leitura {
        chamadasLeitura.append(id)
        if let portao { await portao.esperar() }
        try Task.checkCancellation()
        let leitura = try (redeLeituras[id] ?? .success(ExemplosDeDominio.leitura(id))).get()
        leiturasSalvas[id] = leitura
        return leitura
    }
}
