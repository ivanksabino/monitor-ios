import DesignSystem
import Domain
import Foundation

/// Textos visíveis e acessíveis da seção Dinheiro (`telas/02-dinheiro.md`), derivados do `DinheiroDaPessoa`
/// (testáveis sem View). Dinheiro visual com `FormatoDinheiro.compactoDetalhe`; falado com `porExtensoDetalhe`.
enum DinheiroTextos {
    private static func ano(_ ano: Int) -> String { PerfilTextos.ano(ano) }
    private static func visual(_ valor: Dinheiro) -> String { FormatoDinheiro.compactoDetalhe(centavos: valor.centavos) }
    private static func falado(_ valor: Dinheiro) -> String { FormatoDinheiro.porExtensoDetalhe(centavos: valor.centavos) }

    // MARK: Seção e estados

    /// h2 visualmente oculto "Dinheiro".
    static var titulo: String { L10n.tr("perfil.secao.dinheiro") }
    static var carregando: String { L10n.tr("dinheiro.carregando") }
    static var mensagemErro: String { L10n.tr("dinheiro.erro") }

    static func vazio(ano: Int) -> String {
        L10n.tr("dinheiro.vazio \(self.ano(ano))")
    }

    /// "Mostrando dados salvos de 19 de novembro de 2027" (D-25).
    static func avisoCache(_ data: Date) -> String {
        L10n.tr("dinheiro.aviso_cache \(FormatoData.longa(data))")
    }

    // MARK: Cota

    /// h3: "Cota parlamentar em 2027" (o overline mostra em maiúsculas).
    static func tituloCota(ano: Int) -> String {
        L10n.tr("dinheiro.cota.titulo \(self.ano(ano))")
    }

    static func cotaVazia(ano: Int) -> String {
        L10n.tr("dinheiro.cota.vazio \(self.ano(ano))")
    }

    static func total(_ cota: Cota) -> String { visual(cota.total) }

    /// "média de R$ 11,2 mil por mês, de janeiro a outubro"; com 1 mês só, "em janeiro" (sem média).
    static func media(_ cota: Cota) -> String {
        guard let primeiro = cota.meses.first, let ultimo = cota.meses.last else { return "" }
        if cota.meses.count == 1 {
            return L10n.tr("dinheiro.cota.um_mes \(FormatoData.nomeDoMes(primeiro.mes.mes))")
        }
        return L10n.tr("dinheiro.cota.media \(visual(cota.mediaMensal)) \(FormatoData.nomeDoMes(primeiro.mes.mes)) \(FormatoData.nomeDoMes(ultimo.mes.mes))")
    }

    /// Total + média num elemento: "112,3 mil reais; média de 11,2 mil reais por mês, de janeiro a outubro".
    static func totalFalado(_ cota: Cota) -> String {
        guard let primeiro = cota.meses.first, let ultimo = cota.meses.last else { return falado(cota.total) }
        if cota.meses.count == 1 {
            return L10n.tr("dinheiro.cota.total.label.um_mes \(falado(cota.total)) \(FormatoData.nomeDoMes(primeiro.mes.mes))")
        }
        return L10n.tr("dinheiro.cota.total.label \(falado(cota.total)) \(falado(cota.mediaMensal)) \(FormatoData.nomeDoMes(primeiro.mes.mes)) \(FormatoData.nomeDoMes(ultimo.mes.mes))")
    }

    /// Resumo do gráfico (imagem): "Gasto da cota por mês em 2027, de janeiro a outubro. Maior em março,
    /// 14,2 mil reais; menor em janeiro, 6,1 mil reais."
    static func resumoGrafico(_ cota: Cota, ano: Int) -> String {
        guard let primeiro = cota.meses.first, let ultimo = cota.meses.last,
              let maior = cota.meses.max(by: { $0.valor < $1.valor }),
              let menor = cota.meses.min(by: { $0.valor < $1.valor })
        else { return "" }
        if cota.meses.count == 1 {
            return L10n.tr("dinheiro.cota.grafico.resumo.um_mes \(self.ano(ano)) \(FormatoData.nomeDoMes(primeiro.mes.mes)) \(falado(primeiro.valor))")
        }
        return L10n.tr("dinheiro.cota.grafico.resumo \(self.ano(ano)) \(FormatoData.nomeDoMes(primeiro.mes.mes)) \(FormatoData.nomeDoMes(ultimo.mes.mes)) \(FormatoData.nomeDoMes(maior.mes.mes)) \(falado(maior.valor)) \(FormatoData.nomeDoMes(menor.mes.mes)) \(falado(menor.valor))")
    }

    static var grupoMeses: String { L10n.tr("dinheiro.cota.meses.grupo") }

    /// Barras do gráfico, com a altura relativa ao maior mês.
    static func barras(_ cota: Cota) -> [MonthBarItem] {
        let maior = cota.meses.map(\.valor.centavos).max() ?? 0
        return cota.meses.map { mes in
            MonthBarItem(
                id: mes.mes.texto,
                sigla: FormatoData.siglaDoMes(mes.mes.mes),
                nome: FormatoData.nomeDoMesInicial(mes.mes.mes),
                valor: visual(mes.valor),
                proporcao: maior > 0 ? Double(mes.valor.centavos) / Double(maior) : 0,
                accessibilityLabel: rotuloMes(mes),
                testID: "dinheiro_cota_mes_\(mes.mes.texto)"
            )
        }
    }

    /// "Março, 14,2 mil reais".
    static func rotuloMes(_ mes: MesCota) -> String {
        L10n.tr("dinheiro.cota.mes.label \(FormatoData.nomeDoMesInicial(mes.mes.mes)) \(falado(mes.valor))")
    }

    /// Título do painel: "Outubro: R$ 12,7 mil".
    static func tituloDetalhe(_ mes: MesCota) -> String {
        L10n.tr("dinheiro.cota.detalhe.titulo \(FormatoData.nomeDoMesInicial(mes.mes.mes)) \(visual(mes.valor))")
    }

    /// Corpo do painel (= anúncio da troca de mês): "Maior item: Passagens aéreas. Notas de outubro ainda podem
    /// chegar nos próximos meses."; sem `nota`, só o maior item. `nil` se o servidor não mandou nada.
    static func restoDoDetalhe(_ mes: MesCota) -> String? {
        let maior = mes.maiorItem.map { L10n.tr("dinheiro.cota.detalhe.maior_item \($0)") }
        let partes = [maior, mes.nota].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return partes.isEmpty ? nil : partes.joined(separator: " ")
    }

    /// Painel inteiro para o leitor: "Outubro: 12,7 mil reais. Maior item: …".
    static func detalheFalado(_ mes: MesCota) -> String {
        let titulo = L10n.tr("dinheiro.cota.detalhe.titulo \(FormatoData.nomeDoMesInicial(mes.mes.mes)) \(falado(mes.valor))")
        guard let resto = restoDoDetalhe(mes) else { return titulo }
        return L10n.tr("dinheiro.cota.detalhe.label \(titulo) \(resto)")
    }

    // MARK: Para onde foi

    static var tituloCategorias: String { L10n.tr("dinheiro.categorias.titulo") }

    struct Linha: Equatable {
        let id: String
        let titulo: String
        let detalhe: String?
        /// "CPF 111.222.333-00", só no fornecedor pessoa física (D-42).
        var documento: String?
        let valor: String
        let label: String
        /// Fração para a barra de proporção (só categorias).
        let fracao: Double?
    }

    /// Percentual inteiro, meio para cima, calculado no app (`centavos × 100 / total`).
    static func categorias(_ cota: Cota) -> [Linha] {
        cota.categorias.map { categoria in
            let pct = FormatoDinheiro.percentual(categoria.valor.centavos, de: cota.total.centavos)
            return Linha(
                id: categoria.id,
                titulo: categoria.nome,
                detalhe: nil,
                valor: visual(categoria.valor),
                label: L10n.tr("dinheiro.categoria.label \(categoria.nome) \(falado(categoria.valor)) \(pct)"),
                fracao: cota.total.centavos > 0 ? Double(categoria.valor.centavos) / Double(cota.total.centavos) : 0
            )
        }
    }

    // MARK: Quem mais recebeu

    static var tituloFornecedores: String { L10n.tr("dinheiro.fornecedores.titulo") }

    static func fornecedores(_ cota: Cota) -> [Linha] {
        cota.fornecedores.map { fornecedor in
            let notas = L10n.tr("dinheiro.notas \(fornecedor.notas)")
            let categoria = fornecedor.categoria.lowercased(with: .ptBR)
            let documento = fornecedor.cpf.map { L10n.tr("dinheiro.fornecedor.cpf \($0)") }
            let label = if let documento {
                L10n.tr("dinheiro.fornecedor.label.cpf \(fornecedor.nome) \(documento) \(categoria) \(notas) \(falado(fornecedor.valor))")
            } else {
                L10n.tr("dinheiro.fornecedor.label \(fornecedor.nome) \(categoria) \(notas) \(falado(fornecedor.valor))")
            }
            return Linha(
                id: fornecedor.id,
                titulo: fornecedor.nome,
                detalhe: L10n.tr("dinheiro.fornecedor.detalhe \(fornecedor.categoria) \(notas)"),
                documento: documento,
                valor: visual(fornecedor.valor),
                label: label,
                fracao: nil
            )
        }
    }

    /// "Ver as 214 notas na Câmara" / "no Senado" (plural).
    static func verNotas(total: Int, casa: Casa) -> String {
        switch casa {
        case .camara: L10n.tr("dinheiro.ver_notas.camara \(total)")
        case .senado: L10n.tr("dinheiro.ver_notas.senado \(total)")
        }
    }

    // MARK: Emendas

    static var tituloEmendas: String { L10n.tr("dinheiro.emendas.titulo") }
    static var empenhadoRotulo: String { L10n.tr("dinheiro.emendas.empenhado") }
    static var pagoRotulo: String { L10n.tr("dinheiro.emendas.pago") }
    static func valorVisual(_ valor: Dinheiro) -> String { visual(valor) }

    static func emendasVazio(ano: Int) -> String {
        L10n.tr("dinheiro.emendas.vazio \(self.ano(ano))")
    }

    /// D-22, valor primeiro: "8,4 milhões de reais, empenhados em emendas".
    static func empenhadasFalado(_ emendas: Emendas) -> String {
        L10n.tr("dinheiro.emendas.empenhadas.label \(falado(emendas.empenhadas))")
    }

    /// D-22: "3,1 milhões de reais, já pagos".
    static func pagasFalado(_ emendas: Emendas) -> String {
        L10n.tr("dinheiro.emendas.pagas.label \(falado(emendas.pagas))")
    }

    /// "37% do valor empenhado em emendas já foi pago".
    static func progressoFalado(_ emendas: Emendas) -> String {
        L10n.tr("dinheiro.emendas.progresso.label \(emendas.pagoPct)")
    }

    /// "37% pago. O resto depende do governo federal liberar."; 0% e 100% com texto próprio.
    static func legendaEmendas(_ emendas: Emendas) -> String {
        switch emendas.pagoPct {
        case ...0: L10n.tr("dinheiro.emendas.legenda.nada")
        case 100...: L10n.tr("dinheiro.emendas.legenda.tudo")
        default: L10n.tr("dinheiro.emendas.legenda \(emendas.pagoPct)")
        }
    }

    /// Destinos (estado + área, valor **pago**) + "Outros N destinos". O mesmo estado pode se repetir: o id da linha
    /// é a posição, a partir de 1 (D-47).
    static func destinos(_ emendas: Emendas) -> [Linha] {
        var linhas = emendas.porDestino.enumerated().map { posicao, destino in
            Linha(
                id: "\(posicao + 1)",
                titulo: L10n.tr("dinheiro.emenda.titulo \(destino.nome) \(destino.area)"),
                detalhe: nil,
                valor: visual(destino.pagas),
                label: L10n.tr("dinheiro.emenda.label \(destino.nome) \(destino.area) \(falado(destino.pagas))"),
                fracao: nil
            )
        }
        if let outros = emendas.outros {
            let titulo = L10n.tr("dinheiro.emendas.outros \(outros.destinos)")
            linhas.append(Linha(
                id: idOutros,
                titulo: titulo,
                detalhe: nil,
                valor: visual(outros.pagas),
                label: L10n.tr("dinheiro.emendas.outros.label \(titulo) \(falado(outros.pagas))"),
                fracao: nil
            ))
        }
        return linhas
    }

    /// Id da linha "Outros N destinos" (testID `dinheiro_emendas_outros`).
    static let idOutros = "outros"

    // MARK: Patrimônio

    static var tituloPatrimonio: String { L10n.tr("dinheiro.patrimonio.titulo") }

    static var patrimonioVazio: String { L10n.tr("dinheiro.patrimonio.vazio") }

    struct Bloco: Equatable {
        let eleicao: Int
        let legenda: String
        let valor: String
        let label: String
    }

    static func blocos(_ patrimonio: PatrimonioDeclarado) -> [Bloco] {
        patrimonio.declaracoes.map { declaracao in
            Bloco(
                eleicao: declaracao.eleicao,
                legenda: L10n.tr("dinheiro.patrimonio.eleicao \(ano(declaracao.eleicao))"),
                valor: visual(declaracao.valor),
                label: L10n.tr("dinheiro.patrimonio.bloco.label \(falado(declaracao.valor)) \(ano(declaracao.eleicao))")
            )
        }
    }

    /// "Alta de 27%. Quem declara é a própria candidata; o TSE publica, mas não confere os valores."
    /// Variação omitida se `nil`; "o próprio candidato" para cargo masculino.
    static func notaPatrimonio(_ patrimonio: PatrimonioDeclarado, cargo: Cargo?) -> String {
        let quemDeclara = cargo.map(ehMasculino) == true
            ? L10n.tr("dinheiro.patrimonio.quem_declara.masculino")
            : L10n.tr("dinheiro.patrimonio.quem_declara.feminino")
        guard let variacao = patrimonio.variacaoPct else { return quemDeclara }
        let frase = switch variacao {
        case 1...: L10n.tr("dinheiro.patrimonio.alta \(variacao)")
        case ..<0: L10n.tr("dinheiro.patrimonio.baixa \(-variacao)")
        default: L10n.tr("dinheiro.patrimonio.sem_variacao")
        }
        return L10n.tr("dinheiro.frase_e_resto \(frase) \(quemDeclara)")
    }

    static func ehMasculino(_ cargo: Cargo) -> Bool {
        switch cargo {
        case .deputadoFederal, .senador: true
        case .deputadaFederal, .senadora: false
        }
    }

    // MARK: Como ler e fontes

    static var comoLerTitulo: String { L10n.tr("dinheiro.como_ler.titulo") }

    static func comoLer(casa: Casa) -> String {
        switch casa {
        case .camara: L10n.tr("dinheiro.como_ler.camara")
        case .senado: L10n.tr("dinheiro.como_ler.senado")
        }
    }

    /// "Câmara dos Deputados (cota, atualizada em 19 de novembro de 2027)".
    static func fonte(_ fonte: FonteDado) -> String {
        let cobre = switch fonte.cobre {
        case "cota": L10n.tr("dinheiro.fonte.cobre.cota")
        case "emendas": L10n.tr("dinheiro.fonte.cobre.emendas")
        case "patrimonio": L10n.tr("dinheiro.fonte.cobre.patrimonio")
        default: fonte.cobre
        }
        let frequencia: String? = switch fonte.frequencia {
        case .diaria: L10n.tr("dinheiro.fonte.diaria \(FormatoData.longa(fonte.atualizadoEm))")
        case .semanal: L10n.tr("dinheiro.fonte.semanal")
        case .porEleicao: L10n.tr("dinheiro.fonte.por_eleicao")
        case .desconhecida: nil
        }
        let detalhe = frequencia.map { L10n.tr("dinheiro.fonte.detalhe \(cobre) \($0)") } ?? cobre
        return L10n.tr("dinheiro.fonte \(fonte.nome) \(detalhe)")
    }

    /// Visual: "Fontes: A (…) · B (…) · C (…)".
    static func fontes(_ fontes: [FonteDado]) -> String {
        L10n.tr("dinheiro.fontes \(fontes.map(fonte).joined(separator: L10n.tr("perfil.numeros.fontes.separador")))")
    }

    /// Falado sem o "·": "Fontes: A (…), B (…) e C (…)".
    static func fontesFaladas(_ fontes: [FonteDado]) -> String {
        let formatter = ListFormatter()
        formatter.locale = .ptBR
        let itens = fontes.map(fonte)
        return L10n.tr("dinheiro.fontes \(formatter.string(from: itens) ?? itens.joined(separator: ", "))")
    }
}
