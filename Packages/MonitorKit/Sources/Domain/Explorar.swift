import Foundation

// Aba Explorar (telas/03-explorar.md, api.md § Explorar): bancada federal de uma UF e busca de parlamentares.

/// Parlamentar numa lista do Explorar (bancada, busca): o resumo de sempre mais a presença.
/// `presencaPct == nil` = pessoa sem dias com sessão ainda (a linha mostra só nome e cargo).
public struct PessoaComPresenca: Sendable, Hashable, Identifiable {
    public let pessoa: PessoaResumo
    public let presencaPct: Int?

    public init(pessoa: PessoaResumo, presencaPct: Int?) {
        self.pessoa = pessoa
        self.presencaPct = presencaPct
    }

    public var id: Pessoa.ID { pessoa.id }
}

/// Bancada federal de uma UF numa casa (`GET /v1/bancada`), em ordem alfabética.
/// `itens` são as páginas já carregadas; `total` é o tamanho da bancada inteira.
public struct Bancada: Sendable, Hashable {
    public let uf: String
    public let casa: Casa
    public let total: Int
    public let itens: [PessoaComPresenca]
    /// Cursor da página seguinte (`nil` = fim).
    public let proximoCursor: String?
    public let atualizadoEm: Date?

    public init(uf: String, casa: Casa, total: Int, itens: [PessoaComPresenca], proximoCursor: String?, atualizadoEm: Date?) {
        self.uf = uf
        self.casa = casa
        self.total = total
        self.itens = itens
        self.proximoCursor = proximoCursor
        self.atualizadoEm = atualizadoEm
    }

    /// A mesma bancada como página do `Paginator`.
    public var pagina: Pagina<PessoaComPresenca> {
        Pagina(itens: itens, proximoCursor: proximoCursor)
    }
}

/// Unidades federativas (só a sigla: o nome por extenso é texto de tela e mora no DesignSystem).
public enum UnidadeFederativa {
    /// As 27 siglas, na ordem alfabética do **nome** do estado ("Acre" … "Tocantins"), que é a ordem da lista
    /// "Seu estado".
    public static let siglas: [String] = [
        "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS", "MG", "PA",
        "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC", "SP", "SE", "TO",
    ]

    /// UF da primeira abertura do Explorar (fixture; sem localização, sem pedido de permissão).
    public static let padrao = "PB"

    /// Sigla válida, em maiúsculas (`"pb"` → `"PB"`); fora das 27 → `nil`.
    public static func sigla(_ texto: String) -> String? {
        let sigla = texto.uppercased()
        return siglas.contains(sigla) ? sigla : nil
    }
}

/// Bancada por UF e casa: páginas guardadas na tabela `bancada` + rede (`GET /v1/bancada`), em
/// *stale-while-revalidate*. O card do Explorar usa a primeira página; a tela "Bancada" pagina por cursor.
public protocol BancadaRepository: Sendable {
    /// Páginas salvas, juntas e em ordem, com o cursor da próxima não salva (`nil` = nada salvo).
    func bancadaSalva(uf: String, casa: Casa) async -> Bancada?
    /// Uma página da rede, gravada no cache. `cursor == nil` (primeira) substitui as páginas salvas.
    func buscarBancada(uf: String, casa: Casa, cursor: String?, politica: PoliticaRede) async throws -> Bancada
}

/// Busca de parlamentares por nome, partido ou estado (`GET /v1/busca`). Sem cache e sem paginação no MVP.
/// O termo **nunca** vai para analytics nem para log.
public protocol BuscaRepository: Sendable {
    func buscar(_ termo: String) async throws -> [PessoaComPresenca]
}

/// UF escolhida em "Seu estado", guardada no aparelho (`Preferences`, chave `explorar_uf`).
public protocol PreferenciaDeUF: Sendable {
    /// A UF salva, ou `UnidadeFederativa.padrao` se nunca escolheu.
    func ufSalva() -> String
    func salvar(_ uf: String)
}
