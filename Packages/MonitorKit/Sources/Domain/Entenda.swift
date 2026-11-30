import Foundation

// Aba Entenda (telas/04-entenda.md, api.md § Entenda): conteúdo editorial estático sobre o que cada poder faz,
// não faz, deve ao cidadão e como cobrar, nas três esferas. É o único lugar do app com estadual e municipal
// (educativo, sem monitorar ninguém). O texto vem da API (no futuro, um CMS); o app só tem os rótulos da interface.

/// Esfera de governo do segmentado "Federal | Estadual | Municipal", na ordem do contrato.
public enum Esfera: String, Sendable, Hashable, CaseIterable {
    case federal
    case estadual
    case municipal
}

/// Poder de cada card, na ordem do contrato (Executivo → Legislativo → Judiciário).
public enum Poder: String, Sendable, Hashable, CaseIterable {
    case executivo
    case legislativo
    case judiciario
}

/// Um bloco rotulado do card de um poder ("Faz", "Não faz", "Tem o dever de", "Você pode").
public struct BlocoPoder: Sendable, Hashable {
    public enum Tipo: Sendable, Hashable {
        case faz
        case naoFaz
        case deve
        case vocePode
        /// Tipo que esta versão do app não conhece: a tela **ignora** o bloco (o app não quebra).
        case desconhecido(String)

        /// Lê o `tipo` do contrato (`faz|nao_faz|deve|voce_pode`).
        public init(texto: String) {
            switch texto {
            case "faz": self = .faz
            case "nao_faz": self = .naoFaz
            case "deve": self = .deve
            case "voce_pode": self = .vocePode
            default: self = .desconhecido(texto)
            }
        }

        /// Valor no contrato (`nao_faz`...). Também usado no identificador de teste do bloco.
        public var texto: String {
            switch self {
            case .faz: "faz"
            case .naoFaz: "nao_faz"
            case .deve: "deve"
            case .vocePode: "voce_pode"
            case .desconhecido(let texto): texto
            }
        }

        public var conhecido: Bool {
            if case .desconhecido = self { return false }
            return true
        }
    }

    public let tipo: Tipo
    public let texto: String

    public init(tipo: Tipo, texto: String) {
        self.tipo = tipo
        self.texto = texto
    }
}

/// Link opcional do card ("Ver a bancada do seu estado" → aba Explorar).
public struct LinkPoder: Sendable, Hashable {
    public enum Destino: Sendable, Hashable {
        /// Troca para a aba Explorar, sem empilhar.
        case explorar
        /// Destino que esta versão não conhece: o link não aparece.
        case desconhecido(String)

        public init(texto: String) {
            self = texto == "explorar" ? .explorar : .desconhecido(texto)
        }
    }

    public let destino: Destino
    public let texto: String

    public init(destino: Destino, texto: String) {
        self.destino = destino
        self.texto = texto
    }
}

/// Card de um poder numa esfera. `existe == false` = card tracejado "não existe" (Judiciário municipal).
public struct ConteudoPoder: Sendable, Hashable {
    public let poder: Poder
    /// Nome do órgão ("Presidência da República").
    public let nome: String
    /// Quem compõe ("Presidente, vice e ministérios"); pode vir vazio.
    public let quem: String
    public let existe: Bool
    /// Na ordem do servidor, inclusive os de tipo desconhecido (a tela os descarta).
    public let blocos: [BlocoPoder]
    public let link: LinkPoder?

    public init(poder: Poder, nome: String, quem: String, existe: Bool, blocos: [BlocoPoder], link: LinkPoder?) {
        self.poder = poder
        self.nome = nome
        self.quem = quem
        self.existe = existe
        self.blocos = blocos
        self.link = link
    }
}

/// "Mito ou verdade?" de uma esfera.
public struct Mito: Sendable, Hashable {
    public let pergunta: String
    public let resposta: String

    public init(pergunta: String, resposta: String) {
        self.pergunta = pergunta
        self.resposta = resposta
    }
}

/// O conteúdo de uma esfera.
public struct ConteudoEsfera: Sendable, Hashable {
    public let esfera: Esfera
    /// "Brasil", "Sua cidade"; `nil` no estadual (o app usa a UF do Explorar ou "Seu estado").
    public let onde: String?
    public let nota: String
    public let poderes: [ConteudoPoder]
    public let mito: Mito?

    public init(esfera: Esfera, onde: String?, nota: String, poderes: [ConteudoPoder], mito: Mito?) {
        self.esfera = esfera
        self.onde = onde
        self.nota = nota
        self.poderes = poderes
        self.mito = mito
    }
}

/// Link "Para saber mais" (abre a página de leitura).
public struct LeituraResumo: Sendable, Hashable, Identifiable {
    public let id: String
    public let titulo: String

    public init(id: String, titulo: String) {
        self.id = id
        self.titulo = titulo
    }
}

/// `GET /v1/entenda`: as três esferas e os links "Para saber mais".
public struct Entenda: Sendable, Hashable {
    public let esferas: [ConteudoEsfera]
    public let leituras: [LeituraResumo]
    public let atualizadoEm: Date?

    public init(esferas: [ConteudoEsfera], leituras: [LeituraResumo], atualizadoEm: Date?) {
        self.esferas = esferas
        self.leituras = leituras
        self.atualizadoEm = atualizadoEm
    }

    /// Conteúdo da esfera (`nil` se o servidor não mandou).
    public func esfera(_ esfera: Esfera) -> ConteudoEsfera? {
        esferas.first { $0.esfera == esfera }
    }
}

/// Página de leitura (`GET /v1/entenda/leituras/{id}`): título (h1), seções (h2) com parágrafos e itens de lista,
/// fontes externas e data de atualização.
public struct Leitura: Sendable, Hashable {
    public enum Bloco: Sendable, Hashable {
        /// Título de seção (h2).
        case titulo(String)
        /// Item de lista.
        case item(String)
        case paragrafo(String)
    }

    /// Link externo do rodapé "Fonte:" (abre no navegador do sistema). `url == nil` = só o texto.
    public struct Fonte: Sendable, Hashable {
        public let texto: String
        public let url: URL?

        public init(texto: String, url: URL?) {
            self.texto = texto
            self.url = url
        }
    }

    public let id: String
    public let titulo: String
    public let atualizadoEm: Date?
    /// Blocos conhecidos, em ordem (tipo desconhecido já foi descartado no mapeamento).
    public let blocos: [Bloco]
    public let fontes: [Fonte]

    public init(id: String, titulo: String, atualizadoEm: Date?, blocos: [Bloco], fontes: [Fonte]) {
        self.id = id
        self.titulo = titulo
        self.atualizadoEm = atualizadoEm
        self.blocos = blocos
        self.fontes = fontes
    }
}

/// Conteúdo editorial do Entenda: cache local por 7 dias (tabela `conteudo`, chave = rota) + rede.
/// Mesmo *stale-while-revalidate* dos outros repositórios: ler o salvo e buscar na rede são passos separados.
public protocol EntendaRepository: Sendable {
    /// O que está salvo e ainda vale (menos de 7 dias); `nil` = nada salvo ou vencido.
    func entendaSalvo() async -> Entenda?
    /// Busca na rede, grava no cache e devolve a versão nova.
    func buscarEntenda(politica: PoliticaRede) async throws -> Entenda
    /// Leitura salva e ainda válida (`nil` = nada salvo ou vencido).
    func leituraSalva(_ id: String) async -> Leitura?
    /// Busca a leitura na rede e grava no cache. Id inexistente → `AppError.naoEncontrado`.
    func buscarLeitura(_ id: String, politica: PoliticaRede) async throws -> Leitura
}
