import DesignSystem
import Domain
import SwiftUI

/// Seção Dinheiro do Perfil (`telas/02-dinheiro.md`), renderizada **dentro** do Perfil no lugar da lista de
/// posts. View burra: lê `viewModel.state` e manda ações.
///
/// Acessibilidade: h2 visualmente oculto "Dinheiro" (D-15) → h3 por card; uma parada por linha; gráfico com
/// resumo como imagem e meses no contrato de abas (lista de meses em tamanho de acessibilidade, D-27);
/// destaques com valor primeiro (D-22); datas por extenso (D-25); decorativos fora da árvore.
struct DinheiroView: View {
    let viewModel: DinheiroViewModel
    /// Cargo da pessoa (gênero da nota do patrimônio). `nil` = feminino ("a própria candidata").
    let cargo: Cargo?
    /// O aviso "Mostrando dados salvos" do Perfil já está na tela: o da seção não aparece (um aviso por tela).
    let avisoDoPerfilVisivel: Bool

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverLigado
    @AccessibilityFocusState private var focoNoTitulo: Bool

    var body: some View {
        let state = viewModel.state
        VStack(alignment: .leading, spacing: DSSpace.md) {
            VisuallyHiddenHeading(DinheiroTextos.titulo, level: .h2)
                .accessibilityIdentifier("dinheiro_titulo")
                .accessibilityFocused($focoNoTitulo)

            switch state.status {
            case .carregando:
                esqueleto
            case .erro(let erro):
                erroSemCache(erro)
            case .vazio:
                if let dinheiro = state.dinheiro {
                    avisoCache(state, dinheiro)
                    texto(DinheiroTextos.vazio(ano: dinheiro.ano), id: "dinheiro_vazio", estilo: .body, cor: DSColor.textBody)
                    fontes(dinheiro)
                }
            case .conteudo:
                if let dinheiro = state.dinheiro {
                    avisoCache(state, dinheiro)
                    // D-41: bloco ausente some inteiro; presente e vazio mostra o texto de vazio dentro do card.
                    if let cota = dinheiro.cota {
                        cardCota(cota, ano: dinheiro.ano, mes: state.mesSelecionado)
                        if !cota.vazia {
                            if !cota.categorias.isEmpty { cardCategorias(cota) }
                            if !cota.fornecedores.isEmpty { cardFornecedores(cota, casa: dinheiro.casa) }
                        }
                    }
                    if let emendas = dinheiro.emendas { cardEmendas(emendas, ano: dinheiro.ano) }
                    if let patrimonio = dinheiro.patrimonio { cardPatrimonio(patrimonio) }
                    if dinheiro.cota != nil {
                        // Fala só da cota: sem o bloco, não aparece (D-41).
                        NoteCard(overline: DinheiroTextos.comoLerTitulo, text: DinheiroTextos.comoLer(casa: dinheiro.casa))
                            .accessibilityIdentifier("dinheiro_como_ler")
                    }
                    fontes(dinheiro)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await viewModel.send(.apareceu) }
        .onChange(of: viewModel.efeitos) { _, novos in
            guard !novos.isEmpty else { return }
            for efeito in viewModel.consumirEfeitos() {
                switch efeito {
                case .abrirNoNavegador(let url): openURL(url)
                }
            }
        }
        .onChange(of: Self.ehErro(state.status)) { eraErro, ehErro in
            // "Tentar de novo" deu certo: o botão focado sumiu; com leitor ativo o foco vai para o h2 "Dinheiro"
            // (exceção do a11y-nativo §1). Falhou de novo: o botão continua e o foco fica nele.
            guard eraErro, !ehErro, voiceOverLigado else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                focoNoTitulo = true
            }
        }
    }

    static func ehErro(_ status: DinheiroViewModel.StatusDinheiro) -> Bool {
        if case .erro = status { true } else { false }
    }

    // MARK: - Estados

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: DinheiroTextos.carregando) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SkeletonBlock(height: 220, cornerRadius: DSRadius.lg)
                SkeletonBlock(height: 140, cornerRadius: DSRadius.lg)
                SkeletonBlock(height: 120, cornerRadius: DSRadius.lg)
            }
        }
        .accessibilityIdentifier("dinheiro_carregando")
    }

    private func erroSemCache(_ erro: AppError) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            texto(DinheiroTextos.mensagemErro, id: "dinheiro_erro", estilo: .body, cor: DSColor.textInk)
            if erro.permiteTentarDeNovo {
                PrimaryButton(L10n.tr("perfil.tentar_de_novo"), systemImage: "arrow.clockwise") {
                    enviar(.tocouTentarDeNovo)
                }
                .accessibilityIdentifier("dinheiro_erro_tentar")
            }
        }
    }

    @ViewBuilder
    private func avisoCache(_ state: DinheiroViewModel.State, _ dinheiro: DinheiroDaPessoa) -> some View {
        if state.mostraAvisoCache, !avisoDoPerfilVisivel {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                Image(systemName: "icloud.slash")
                    .accessibilityHidden(true)
                Text(verbatim: DinheiroTextos.avisoCache(dinheiro.atualizadoEm))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dsFont(.caption)
            .foregroundStyle(Color.ds(DSColor.textBody))
            .padding(.horizontal, DSSpace.md)
            .padding(.vertical, DSSpace.sm)
            .background(Color.ds(DSColor.segmentTrack), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dinheiro_aviso_cache")
        }
    }

    // MARK: - Cota

    private func cardCota(_ cota: Cota, ano: Int, mes: AnoMes?) -> some View {
        Card {
            SectionHeader(DinheiroTextos.tituloCota(ano: ano), level: .h3, style: .overline)
                .accessibilityIdentifier("dinheiro_cota_titulo")
            if cota.vazia {
                texto(DinheiroTextos.cotaVazia(ano: ano), id: "dinheiro_cota_vazio", estilo: .body, cor: DSColor.textBody)
            } else {
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    Text(verbatim: DinheiroTextos.total(cota))
                        .dsFont(.display)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: DinheiroTextos.media(cota))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: DinheiroTextos.totalFalado(cota)))
                .accessibilityIdentifier("dinheiro_cota_total")

                MonthBarChart(
                    DinheiroTextos.barras(cota),
                    selection: Binding(
                        get: { mes?.texto },
                        set: { novo in
                            guard let novo, let anoMes = AnoMes(texto: novo) else { return }
                            enviar(.tocouMes(anoMes))
                        }
                    ),
                    summary: DinheiroTextos.resumoGrafico(cota, ano: ano),
                    summaryTestID: "dinheiro_cota_resumo_grafico",
                    groupLabel: DinheiroTextos.grupoMeses,
                    groupTestID: "dinheiro_cota_meses"
                )
                .padding(.top, DSSpace.sm)

                if let mes, let mesCota = cota.mes(mes) {
                    detalhe(mesCota)
                }
            }
        }
    }

    private func detalhe(_ mes: MesCota) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            Text(verbatim: DinheiroTextos.tituloDetalhe(mes))
                .dsFont(.label)
                .foregroundStyle(Color.ds(DSColor.textInk))
            if let resto = DinheiroTextos.restoDoDetalhe(mes) {
                Text(verbatim: resto)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textBody))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, DSSpace.md)
        .background(Color.ds(DSColor.bgCanvas), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: DinheiroTextos.detalheFalado(mes)))
        .accessibilityIdentifier("dinheiro_cota_detalhe")
    }

    private func cardCategorias(_ cota: Cota) -> some View {
        Card {
            SectionHeader(DinheiroTextos.tituloCategorias, level: .h3)
                .accessibilityIdentifier("dinheiro_categorias_titulo")
            VStack(alignment: .leading, spacing: DSSpace.md) {
                ForEach(Array(DinheiroTextos.categorias(cota).enumerated()), id: \.element.id) { indice, linha in
                    ValueRow(
                        title: linha.titulo,
                        value: linha.valor,
                        proportion: .init(fraction: linha.fracao ?? 0, fill: indice == 0 ? .accent : .neutral),
                        accessibilityLabel: linha.label
                    )
                    .accessibilityIdentifier("dinheiro_categoria_\(linha.id)")
                }
            }
        }
    }

    private func cardFornecedores(_ cota: Cota, casa: Casa) -> some View {
        Card {
            SectionHeader(DinheiroTextos.tituloFornecedores, level: .h3)
                .accessibilityIdentifier("dinheiro_fornecedores_titulo")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(DinheiroTextos.fornecedores(cota), id: \.id) { linha in
                    ValueRow(
                        title: linha.titulo,
                        titleBold: true,
                        detail: linha.detalhe,
                        secondDetail: linha.documento,
                        value: linha.valor,
                        showsDivider: true,
                        accessibilityLabel: linha.label
                    )
                    .accessibilityIdentifier("dinheiro_fornecedor_\(linha.id)")
                }
            }
            if cota.notasURL != nil {
                ExternalLinkRow(DinheiroTextos.verNotas(total: cota.notasTotal, casa: casa)) {
                    enviar(.tocouVerNotas)
                }
                .accessibilityIdentifier("dinheiro_ver_notas")
            }
        }
    }

    // MARK: - Emendas

    private func cardEmendas(_ emendas: Emendas, ano: Int) -> some View {
        Card {
            SectionHeader(DinheiroTextos.tituloEmendas, level: .h3)
                .accessibilityIdentifier("dinheiro_emendas_titulo")
            if emendas.vazia {
                texto(DinheiroTextos.emendasVazio(ano: ano), id: "dinheiro_emendas_vazio", estilo: .body, cor: DSColor.textBody)
            } else {
                EmpenhadoEPago(
                    empenhado: destaque(DinheiroTextos.empenhadoRotulo, emendas.empenhadas, label: DinheiroTextos.empenhadasFalado(emendas))
                        .accessibilityIdentifier("dinheiro_emendas_empenhadas"),
                    pago: destaque(DinheiroTextos.pagoRotulo, emendas.pagas, label: DinheiroTextos.pagasFalado(emendas))
                        .accessibilityIdentifier("dinheiro_emendas_pagas")
                )
                ProportionBar(
                    fraction: Double(emendas.pagoPct) / 100,
                    height: 12,
                    fill: .accent,
                    track: .segment,
                    accessibilityLabel: DinheiroTextos.progressoFalado(emendas)
                )
                .accessibilityIdentifier("dinheiro_emendas_progresso")
                texto(DinheiroTextos.legendaEmendas(emendas), id: "dinheiro_emendas_legenda", estilo: .caption, cor: DSColor.textMuted)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(DinheiroTextos.destinos(emendas), id: \.id) { linha in
                        ValueRow(title: linha.titulo, value: linha.valor, showsDivider: true, accessibilityLabel: linha.label)
                            .accessibilityIdentifier(linha.id == DinheiroTextos.idOutros ? "dinheiro_emendas_outros" : "dinheiro_emenda_\(linha.id)")
                    }
                }
            }
            if let nota = emendas.nota {
                texto(nota, id: "dinheiro_emendas_nota", estilo: .caption, cor: DSColor.textMuted)
            }
        }
    }

    /// "Empenhado **R$ 8,4 mi**": um elemento, valor primeiro no label (D-22).
    private func destaque(_ rotulo: String, _ valor: Dinheiro, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.xs) {
            Text(verbatim: rotulo)
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textBody))
            Text(verbatim: DinheiroTextos.valorVisual(valor))
                .dsFont(.label)
                .foregroundStyle(Color.ds(DSColor.textInk))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }

    // MARK: - Patrimônio

    private func cardPatrimonio(_ patrimonio: PatrimonioDeclarado) -> some View {
        let blocos = DinheiroTextos.blocos(patrimonio)
        return Card {
            SectionHeader(DinheiroTextos.tituloPatrimonio, level: .h3)
                .accessibilityIdentifier("dinheiro_patrimonio_titulo")
            if patrimonio.vazio {
                texto(DinheiroTextos.patrimonioVazio, id: "dinheiro_patrimonio_vazio", estilo: .body, cor: DSColor.textBody)
            } else {
                if blocos.count == 1, let bloco = blocos.first {
                    tile(bloco)
                } else {
                    AdaptiveGrid {
                        ForEach(blocos, id: \.eleicao) { tile($0) }
                    }
                }
                texto(DinheiroTextos.notaPatrimonio(patrimonio, cargo: cargo), id: "dinheiro_patrimonio_nota", estilo: .caption, cor: DSColor.textMuted)
            }
        }
    }

    private func tile(_ bloco: DinheiroTextos.Bloco) -> some View {
        ValueTile(caption: bloco.legenda, value: bloco.valor, accessibilityLabel: bloco.label)
            .accessibilityIdentifier("dinheiro_patrimonio_\(PerfilTextos.ano(bloco.eleicao))")
    }

    // MARK: - Fontes e apoio

    /// Só as fontes de bloco presente (D-41); sem nenhuma, a linha some.
    @ViewBuilder
    private func fontes(_ dinheiro: DinheiroDaPessoa) -> some View {
        let fontes = dinheiro.fontesDosBlocos
        if !fontes.isEmpty {
            Text(verbatim: DinheiroTextos.fontes(fontes))
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DSSpace.xs)
                .accessibilityLabel(Text(verbatim: DinheiroTextos.fontesFaladas(fontes)))
                .accessibilityIdentifier("dinheiro_fontes")
        }
    }

    private func texto(_ texto: String, id: String, estilo: DSTextStyle, cor: ColorToken) -> some View {
        Text(verbatim: texto)
            .dsFont(estilo)
            .foregroundStyle(Color.ds(cor))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(id)
    }

    private func enviar(_ action: DinheiroViewModel.Action) {
        Task { await viewModel.send(action) }
    }
}

// MARK: - Partes

/// Card da seção: `bg/surface`, borda `line/border`, raio 16, padding 16. Só visual (não vira elemento).
private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DSSpace.lg)
        .background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                .strokeBorder(Color.ds(DSColor.lineBorder), lineWidth: 1)
                .accessibilityHidden(true)
        }
    }
}

/// "Empenhado | Já pago" lado a lado; empilha em tamanho de acessibilidade ou quando não cabe.
private struct EmpenhadoEPago<Empenhado: View, Pago: View>: View {
    let empenhado: Empenhado
    let pago: Pago
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: DSSpace.xs) { empenhado; pago }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { empenhado; Spacer(minLength: DSSpace.md); pago }
                VStack(alignment: .leading, spacing: DSSpace.xs) { empenhado; pago }
            }
        }
    }
}
