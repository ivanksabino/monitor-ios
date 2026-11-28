import DesignSystem
import Domain
import Foundation

/// Strings do FeatureExplorar, no String Catalog do módulo (`Resources/Localizable.xcstrings`, base pt-BR).
enum L10n {
    static func tr(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module, locale: Locale(identifier: "pt_BR"))
    }
}

/// Textos montados da aba Explorar (visíveis e falados). Ficam fora da View para os testes conferirem sem renderizar.
enum ExplorarTextos {
    // MARK: - Estado

    /// "Paraíba".
    static func nomeDaUF(_ uf: String) -> String { FormatoParlamentar.uf(uf) }

    /// "Seu estado: Paraíba".
    static func linhaUF(_ uf: String) -> String { L10n.tr("explorar.uf.linha \(nomeDaUF(uf))") }

    /// "Mostrando a bancada de Pernambuco" (anúncio depois de trocar de UF).
    static func anuncioUF(_ uf: String) -> String {
        L10n.tr("explorar.uf.anuncio \(FormatoParlamentar.ufComPreposicao(uf))")
    }

    // MARK: - Card da bancada

    /// Overline do card: "Deputados federais" / "Senadores".
    static func grupo(_ casa: Casa) -> String {
        switch casa {
        case .camara: L10n.tr("explorar.grupo.camara")
        case .senado: L10n.tr("explorar.grupo.senado")
        }
    }

    /// "12 da Paraíba".
    static func total(_ total: Int, uf: String) -> String {
        L10n.tr("explorar.grupo.total \(total) \(FormatoParlamentar.ufComPreposicao(uf))")
    }

    /// Cabeçalho h3 do card, um elemento só: "Deputados federais, 12 da Paraíba".
    static func grupoLabel(_ casa: Casa, total: Int, uf: String) -> String {
        juntar(grupo(casa), self.total(total, uf: uf))
    }

    /// Link do rodapé do card: "Ver os 12 deputados da Paraíba" / "Ver os 3 senadores da Paraíba".
    static func verTodos(_ casa: Casa, total: Int, uf: String) -> String {
        let parte = switch casa {
        case .camara: L10n.tr("explorar.ver_todos.camara \(total)")
        case .senado: L10n.tr("explorar.ver_todos.senado \(total)")
        }
        return comUF(parte, uf)
    }

    // MARK: - Linha de pessoa

    /// "92%".
    static func presencaValor(_ pct: Int) -> String { L10n.tr("explorar.presenca.valor \(pct)") }

    /// "presença".
    static var presencaRotulo: String { L10n.tr("explorar.presenca.rotulo") }

    /// Subtítulo visível. Bancada: "Deputada federal · PEX"; busca (com a UF): "Deputada federal · PEX · Paraíba".
    static func subtitulo(_ pessoa: PessoaResumo, comUF: Bool) -> String {
        if comUF {
            return FormatoParlamentar.subtitulo(cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
        }
        return L10n.tr("explorar.pessoa.subtitulo \(FormatoParlamentar.cargo(pessoa.cargo.rawValue)) \(pessoa.partido)")
    }

    /// Nome acessível da linha, sem os pontos médios: "Ana Ribeiro, Deputada federal, PEX, 92% de presença"
    /// (com a UF na busca: "…, PEX, Paraíba, 92% de presença"). Sem presença, só nome, cargo e partido (e UF).
    static func label(_ item: PessoaComPresenca, comUF: Bool) -> String {
        let pessoa = item.pessoa
        let identificacao = comUF
            ? FormatoParlamentar.label(nome: pessoa.nome, cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
            : juntar(pessoa.nome, juntar(FormatoParlamentar.cargo(pessoa.cargo.rawValue), pessoa.partido))
        guard let pct = item.presencaPct else { return identificacao }
        return juntar(identificacao, L10n.tr("explorar.presenca.label \(pct)"))
    }

    // MARK: - Busca

    /// Anúncio único quando a busca responde: "3 resultados", "1 resultado", "Nenhum resultado".
    static func anuncioResultados(_ quantidade: Int) -> String {
        quantidade == 0 ? L10n.tr("explorar.busca.nenhum") : L10n.tr("explorar.busca.resultados \(quantidade)")
    }

    /// "Ninguém encontrado para “fulano”. A busca é por nome, partido ou estado."
    static func semResultado(_ termo: String) -> String { L10n.tr("explorar.busca.vazio \(termo)") }

    // MARK: - Tela Bancada

    /// h1 da tela "Bancada": "Deputados federais da Paraíba" / "Senadores da Paraíba".
    static func tituloBancada(_ casa: Casa, uf: String) -> String { comUF(grupo(casa), uf) }

    /// Fim da lista: "Você viu os 12 deputados da Paraíba".
    static func fimBancada(_ casa: Casa, quantidade: Int, uf: String) -> String {
        let parte = switch casa {
        case .camara: L10n.tr("bancada.fim.camara \(quantidade)")
        case .senado: L10n.tr("bancada.fim.senado \(quantidade)")
        }
        return comUF(parte, uf)
    }

    // MARK: - Apoio

    /// "Deputados federais" + "PB" → "Deputados federais da Paraíba".
    static func comUF(_ texto: String, _ uf: String) -> String {
        L10n.tr("explorar.com_uf \(texto) \(FormatoParlamentar.ufComPreposicao(uf))")
    }

    /// "a" + "b" → "a, b" (partes de um nome acessível).
    static func juntar(_ primeiro: String, _ segundo: String) -> String {
        L10n.tr("explorar.partes \(primeiro) \(segundo)")
    }
}

// MARK: - Conteúdo fixo desta entrega (temas e listas abrem "Em breve")

/// Card de "Por tema". Os números são fictícios (protótipo); a lista por tema chega na F1.5.
public struct TemaExplorar: Sendable, Hashable, Identifiable {
    /// Slug do identificador `explorar_tema_<slug>`.
    public let slug: String
    public let nome: String
    public let projetosAndando: Int

    public var id: String { slug }

    /// "38 projetos andando".
    public var info: String { L10n.tr("explorar.tema.projetos \(projetosAndando)") }

    /// "Saúde, 38 projetos andando".
    public var label: String { ExplorarTextos.juntar(nome, info) }

    /// Os 6 temas do protótipo, na ordem dele.
    public static var todos: [TemaExplorar] {
        [
            TemaExplorar(slug: "saude", nome: L10n.tr("explorar.tema.saude"), projetosAndando: 38),
            TemaExplorar(slug: "educacao", nome: L10n.tr("explorar.tema.educacao"), projetosAndando: 27),
            TemaExplorar(slug: "transporte", nome: L10n.tr("explorar.tema.transporte"), projetosAndando: 19),
            TemaExplorar(slug: "seguranca", nome: L10n.tr("explorar.tema.seguranca"), projetosAndando: 33),
            TemaExplorar(slug: "meio_ambiente", nome: L10n.tr("explorar.tema.meio_ambiente"), projetosAndando: 14),
            TemaExplorar(slug: "impostos", nome: L10n.tr("explorar.tema.impostos"), projetosAndando: 22),
        ]
    }
}

/// Linha de "Listas para fiscalizar". A UF da fonte segue o "Seu estado" escolhido.
public struct ListaExplorar: Sendable, Hashable, Identifiable {
    /// Slug do identificador `explorar_lista_<slug>`.
    public let slug: String
    public let titulo: String
    /// Visível: "Deputados da Paraíba · Câmara · atualizado hoje".
    public let fonte: String
    /// Falado, sem os pontos médios: "Deputados da Paraíba, Câmara, atualizado hoje".
    public let fonteFalada: String

    public var id: String { slug }

    /// "Quem mais faltou em outubro. Deputados da Paraíba, Câmara, atualizado hoje".
    public var label: String { L10n.tr("explorar.lista.label \(titulo) \(fonteFalada)") }

    /// As 4 listas do protótipo, na ordem dele, com a UF escolhida.
    public static func todas(uf: String) -> [ListaExplorar] {
        let deUF = FormatoParlamentar.ufComPreposicao(uf)
        return [
            ListaExplorar(
                slug: "faltas_outubro",
                titulo: L10n.tr("explorar.lista.faltas_outubro.titulo"),
                fonte: L10n.tr("explorar.lista.faltas_outubro.fonte \(deUF)"),
                fonteFalada: L10n.tr("explorar.lista.faltas_outubro.fonte.label \(deUF)")
            ),
            ListaExplorar(
                slug: "gastos_cota",
                titulo: L10n.tr("explorar.lista.gastos_cota.titulo"),
                fonte: L10n.tr("explorar.lista.gastos_cota.fonte \(deUF)"),
                fonteFalada: L10n.tr("explorar.lista.gastos_cota.fonte.label \(deUF)")
            ),
            ListaExplorar(
                slug: "projetos_semana",
                titulo: L10n.tr("explorar.lista.projetos_semana.titulo"),
                fonte: L10n.tr("explorar.lista.projetos_semana.fonte"),
                fonteFalada: L10n.tr("explorar.lista.projetos_semana.fonte.label")
            ),
            ListaExplorar(
                slug: "emendas_bancada",
                titulo: L10n.tr("explorar.lista.emendas_bancada.titulo"),
                fonte: L10n.tr("explorar.lista.emendas_bancada.fonte \(deUF)"),
                fonteFalada: L10n.tr("explorar.lista.emendas_bancada.fonte.label \(deUF)")
            ),
        ]
    }
}
