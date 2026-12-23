import DesignSystem
import Domain
import Foundation

/// Textos visíveis e acessíveis do Perfil, derivados da `Pessoa` (testáveis sem View).
/// Valor técnico vira humano no nome acessível (a11y-nativo §7): "R$ 112 mil" → "112 mil reais".
enum PerfilTextos {
    /// Ano como texto puro ("2027"). Interpolar o `Int` direto no `LocalizationValue` agrupa milhar ("2.027").
    static func ano(_ ano: Int) -> String {
        String(ano)
    }

    // MARK: Cabeçalho

    static func subtitulo(_ pessoa: Pessoa) -> String {
        FormatoParlamentar.subtitulo(cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
    }

    static func subtituloFalado(_ pessoa: Pessoa) -> String {
        FormatoParlamentar.subtituloFalado(cargo: pessoa.cargo.rawValue, partido: pessoa.partido, uf: pessoa.uf)
    }

    /// "Em exercício" · "Mandato 2027–2031" · "1º mandato" (o último some sem `mandato.numero`, D-39).
    static func chips(_ pessoa: Pessoa) -> [ChipModel] {
        var chips = [
            pessoa.emExercicio
                ? ChipModel(L10n.tr("perfil.chip.em_exercicio"), tone: .accent)
                : ChipModel(L10n.tr("perfil.chip.fora_de_exercicio")),
            ChipModel(L10n.tr("perfil.chip.mandato \(ano(pessoa.mandato.inicio)) \(ano(pessoa.mandato.fim))")),
        ]
        if let numero = pessoa.mandato.numero {
            chips.append(ChipModel(L10n.tr("perfil.chip.numero_mandato \(numero)")))
        }
        return chips
    }

    // MARK: Resumo

    struct Stat: Equatable {
        /// Sufixo do identificador (`perfil_stat_<chave>`).
        let chave: String
        let valor: String
        let legenda: String
        let label: String
    }

    /// Sem o ano, "Resumo do mandato" (a11y-nativo §2).
    static func tituloResumo(_ resumo: ResumoMandato) -> String {
        guard let anoResumo = resumo.ano else { return L10n.tr("perfil.resumo.titulo.sem_ano") }
        return L10n.tr("perfil.resumo.titulo \(ano(anoResumo))")
    }

    /// Só os números que o servidor tem (D-39): ausente some, zero aparece. Vazio = segmento sem números.
    static func stats(_ resumo: ResumoMandato?) -> [Stat] {
        guard let resumo else { return [] }
        var stats: [Stat] = []
        if let presenca = resumo.presencaPct {
            stats.append(Stat(
                chave: "presenca",
                valor: L10n.tr("perfil.resumo.presenca.valor \(presenca)"),
                legenda: L10n.tr("perfil.resumo.presenca.legenda"),
                label: L10n.tr("perfil.resumo.presenca.label \(presenca)")
            ))
        }
        if let projetos = resumo.projetosApresentados {
            stats.append(Stat(
                chave: "projetos",
                valor: projetos.formatted(.number.locale(Locale(identifier: "pt_BR"))),
                legenda: projetos == 1 ? L10n.tr("perfil.resumo.projetos.legenda.um") : L10n.tr("perfil.resumo.projetos.legenda"),
                label: L10n.tr("perfil.resumo.projetos.label \(projetos)")
            ))
        }
        if let cota = resumo.cota {
            let porExtenso = FormatoDinheiro.porExtenso(centavos: cota.centavos)
            let anoResumo = resumo.ano.map(ano)
            stats.append(Stat(
                chave: "cota",
                valor: FormatoDinheiro.compacto(centavos: cota.centavos),
                legenda: anoResumo.map { L10n.tr("perfil.resumo.cota.legenda \($0)") } ?? L10n.tr("perfil.resumo.cota.legenda.sem_ano"),
                label: anoResumo.map { L10n.tr("perfil.resumo.cota.label \(porExtenso) \($0)") }
                    ?? L10n.tr("perfil.resumo.cota.label.sem_ano \(porExtenso)")
            ))
        }
        if let emendas = resumo.emendasEmpenhadas {
            stats.append(Stat(
                chave: "emendas",
                valor: FormatoDinheiro.compacto(centavos: emendas.centavos),
                legenda: L10n.tr("perfil.resumo.emendas.legenda"),
                label: L10n.tr("perfil.resumo.emendas.label \(FormatoDinheiro.porExtenso(centavos: emendas.centavos))")
            ))
        }
        return stats
    }

    // MARK: Em números

    struct LinhaDeDado: Equatable {
        let chave: String
        let valor: String
        let label: String
    }

    static var tituloNumeros: String { L10n.tr("perfil.numeros.titulo") }

    static func tituloPresenca(_ presencas: [Bool]) -> String {
        L10n.tr("perfil.numeros.presenca.titulo \(presencas.count)")
    }

    /// Presença para a grade; sem o dado ou sem nenhum dia com sessão, `nil` (a grade some, D-39).
    static func presencas(_ pessoa: Pessoa) -> [Bool]? {
        pessoa.numeros?.presencaUltimas.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Só as linhas com dado (D-39): ausente some, zero aparece.
    static func linhas(_ pessoa: Pessoa) -> [LinhaDeDado] {
        guard let numeros = pessoa.numeros else { return [] }
        var linhas: [LinhaDeDado] = []
        // O ano da cota só vem em `resumo.ano`; sem ele, a chave e a frase perdem só o ano.
        if let cota = numeros.cota {
            let porExtenso = FormatoDinheiro.porExtenso(centavos: cota.centavos)
            let anoResumo = pessoa.resumo?.ano.map(ano)
            linhas.append(LinhaDeDado(
                chave: anoResumo.map { L10n.tr("perfil.numeros.cota.chave \($0)") } ?? L10n.tr("perfil.numeros.cota.chave.sem_ano"),
                valor: FormatoDinheiro.completo(centavos: cota.centavos),
                label: anoResumo.map { L10n.tr("perfil.numeros.cota.label \($0) \(porExtenso)") }
                    ?? L10n.tr("perfil.numeros.cota.label.sem_ano \(porExtenso)")
            ))
        }
        // A linha é das pagas: sem as empenhadas mostra só esse valor; só com as empenhadas, some.
        if let pagas = numeros.emendasPagas?.centavos {
            let compacto = FormatoDinheiro.compacto(centavos: pagas)
            let porExtenso = FormatoDinheiro.porExtenso(centavos: pagas)
            let empenhadas = numeros.emendasEmpenhadas?.centavos
            linhas.append(LinhaDeDado(
                chave: L10n.tr("perfil.numeros.emendas.chave"),
                valor: empenhadas.map { L10n.tr("perfil.numeros.emendas.valor \(compacto) \(FormatoDinheiro.compacto(centavos: $0))") } ?? compacto,
                label: empenhadas.map { L10n.tr("perfil.numeros.emendas.label \(porExtenso) \(FormatoDinheiro.porExtenso(centavos: $0))") }
                    ?? L10n.tr("perfil.numeros.emendas.label.so_pagas \(porExtenso)")
            ))
        }
        if let patrimonio = numeros.patrimonioTSE {
            linhas.append(LinhaDeDado(
                chave: L10n.tr("perfil.numeros.patrimonio.chave \(ano(patrimonio.ano))"),
                valor: FormatoDinheiro.completo(centavos: patrimonio.valor.centavos),
                label: L10n.tr("perfil.numeros.patrimonio.label \(ano(patrimonio.ano)) \(FormatoDinheiro.porExtenso(centavos: patrimonio.valor.centavos))")
            ))
        }
        if let partido = numeros.votouComPartidoPct {
            linhas.append(LinhaDeDado(
                chave: L10n.tr("perfil.numeros.partido.chave"),
                valor: L10n.tr("perfil.resumo.presenca.valor \(partido)"),
                label: L10n.tr("perfil.numeros.partido.label \(partido)")
            ))
        }
        return linhas
    }

    /// Segmento sem nenhum número para mostrar (D-39).
    static var numerosIndisponiveis: String { L10n.tr("perfil.numeros_indisponiveis") }

    /// "fontes: câmara dos deputados · tse · portal da transparência".
    static func fontes(_ fontes: [String]) -> String {
        let lista = fontes.map { $0.lowercased(with: Locale(identifier: "pt_BR")) }
            .joined(separator: L10n.tr("perfil.numeros.fontes.separador"))
        return L10n.tr("perfil.numeros.fontes \(lista)")
    }

    /// Falado com o texto original (B4): "Fontes: Câmara dos Deputados, TSE e Portal da Transparência".
    /// A minúscula é só do visual mono; sem o ponto médio.
    static func fontesFaladas(_ fontes: [String]) -> String {
        let formatter = ListFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        let lista = formatter.string(from: fontes) ?? fontes.joined(separator: ", ")
        return L10n.tr("perfil.numeros.fontes.label \(lista)")
    }

    // MARK: Seções e estados

    static func titulo(_ secao: PerfilViewModel.Secao) -> String {
        switch secao {
        case .posts: L10n.tr("perfil.secao.posts")
        case .sobre: L10n.tr("perfil.secao.sobre")
        case .atuacao: L10n.tr("perfil.secao.atuacao")
        case .dinheiro: L10n.tr("perfil.secao.dinheiro")
        case .votos: L10n.tr("perfil.secao.votos")
        case .imprensa: L10n.tr("perfil.secao.imprensa")
        }
    }

    static func titulo(_ segmento: PerfilViewModel.Segmento) -> String {
        switch segmento {
        case .resumo: L10n.tr("perfil.segmento.resumo")
        case .emNumeros: L10n.tr("perfil.segmento.numeros")
        }
    }

    static func mensagem(_ erro: AppError) -> String {
        switch erro {
        case .semConexao: L10n.tr("perfil.erro.sem_conexao")
        case .naoEncontrado: L10n.tr("perfil.erro.nao_encontrado")
        case .muitasRequisicoes: L10n.tr("perfil.erro.muitas_requisicoes")
        case .servidorIndisponivel: L10n.tr("perfil.erro.servidor")
        case .naoAutorizado, .dadosInvalidos, .desconhecido: L10n.tr("perfil.erro.generico")
        }
    }

    static func compartilharLabel(_ pessoa: Pessoa?) -> String {
        guard let pessoa else { return L10n.tr("perfil.compartilhar.label.generico") }
        return L10n.tr("perfil.compartilhar.label \(pessoa.nome)")
    }
}
