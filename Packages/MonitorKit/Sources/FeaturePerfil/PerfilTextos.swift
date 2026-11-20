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

    /// "Em exercício" · "Mandato 2027–2031" · "1º mandato".
    static func chips(_ pessoa: Pessoa) -> [ChipModel] {
        [
            pessoa.emExercicio
                ? ChipModel(L10n.tr("perfil.chip.em_exercicio"), tone: .accent)
                : ChipModel(L10n.tr("perfil.chip.fora_de_exercicio")),
            ChipModel(L10n.tr("perfil.chip.mandato \(ano(pessoa.mandato.inicio)) \(ano(pessoa.mandato.fim))")),
            ChipModel(L10n.tr("perfil.chip.numero_mandato \(pessoa.mandato.numero)")),
        ]
    }

    // MARK: Resumo

    struct Stat: Equatable {
        /// Sufixo do identificador (`perfil_stat_<chave>`).
        let chave: String
        let valor: String
        let legenda: String
        let label: String
    }

    static func tituloResumo(_ resumo: ResumoMandato) -> String {
        L10n.tr("perfil.resumo.titulo \(ano(resumo.ano))")
    }

    static func stats(_ resumo: ResumoMandato) -> [Stat] {
        let projetos = resumo.projetosApresentados
        return [
            Stat(
                chave: "presenca",
                valor: L10n.tr("perfil.resumo.presenca.valor \(resumo.presencaPct)"),
                legenda: L10n.tr("perfil.resumo.presenca.legenda"),
                label: L10n.tr("perfil.resumo.presenca.label \(resumo.presencaPct)")
            ),
            Stat(
                chave: "projetos",
                valor: projetos.formatted(.number.locale(Locale(identifier: "pt_BR"))),
                legenda: projetos == 1 ? L10n.tr("perfil.resumo.projetos.legenda.um") : L10n.tr("perfil.resumo.projetos.legenda"),
                label: L10n.tr("perfil.resumo.projetos.label \(projetos)")
            ),
            Stat(
                chave: "cota",
                valor: FormatoDinheiro.compacto(centavos: resumo.cota.centavos),
                legenda: L10n.tr("perfil.resumo.cota.legenda \(ano(resumo.ano))"),
                label: L10n.tr("perfil.resumo.cota.label \(FormatoDinheiro.porExtenso(centavos: resumo.cota.centavos)) \(ano(resumo.ano))")
            ),
            Stat(
                chave: "emendas",
                valor: FormatoDinheiro.compacto(centavos: resumo.emendasIndicadas.centavos),
                legenda: L10n.tr("perfil.resumo.emendas.legenda"),
                label: L10n.tr("perfil.resumo.emendas.label \(FormatoDinheiro.porExtenso(centavos: resumo.emendasIndicadas.centavos))")
            ),
        ]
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

    static func linhas(_ pessoa: Pessoa) -> [LinhaDeDado] {
        let numeros = pessoa.numeros
        let anoResumo = ano(pessoa.resumo.ano)
        let pagas = numeros.emendasPagas.centavos
        let indicadas = numeros.emendasIndicadas.centavos
        let patrimonio = numeros.patrimonioTSE
        return [
            LinhaDeDado(
                chave: L10n.tr("perfil.numeros.cota.chave \(anoResumo)"),
                valor: FormatoDinheiro.completo(centavos: numeros.cota.centavos),
                label: L10n.tr("perfil.numeros.cota.label \(anoResumo) \(FormatoDinheiro.porExtenso(centavos: numeros.cota.centavos))")
            ),
            LinhaDeDado(
                chave: L10n.tr("perfil.numeros.emendas.chave"),
                valor: L10n.tr("perfil.numeros.emendas.valor \(FormatoDinheiro.compacto(centavos: pagas)) \(FormatoDinheiro.compacto(centavos: indicadas))"),
                label: L10n.tr("perfil.numeros.emendas.label \(FormatoDinheiro.porExtenso(centavos: pagas)) \(FormatoDinheiro.porExtenso(centavos: indicadas))")
            ),
            LinhaDeDado(
                chave: L10n.tr("perfil.numeros.patrimonio.chave \(ano(patrimonio.ano))"),
                valor: FormatoDinheiro.completo(centavos: patrimonio.valor.centavos),
                label: L10n.tr("perfil.numeros.patrimonio.label \(ano(patrimonio.ano)) \(FormatoDinheiro.porExtenso(centavos: patrimonio.valor.centavos))")
            ),
            LinhaDeDado(
                chave: L10n.tr("perfil.numeros.partido.chave"),
                valor: L10n.tr("perfil.resumo.presenca.valor \(numeros.votouComPartidoPct)"),
                label: L10n.tr("perfil.numeros.partido.label \(numeros.votouComPartidoPct)")
            ),
        ]
    }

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
