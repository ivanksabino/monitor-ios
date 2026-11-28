import Analytics
import DesignSystem
import Domain
import Routing
import SwiftUI

/// Aba Explorar (telas/03-explorar.md). View burra: lê `viewModel.state` e manda ações.
///
/// Acessibilidade (a11y-nativo.md): "Explorar" = h1 sem foco forçado; "Sua bancada em Brasília", "Por tema" e
/// "Listas para fiscalizar" = h2; o overline + total do card = **um** h3; segmentado Câmara/Senado no contrato de
/// abas; cada pessoa, tema e lista é **um** botão; decorativos (lupa, alfinete, avatar, chevrons, borda colorida)
/// fora da árvore; foco devolvido ao "Mudar estado" quando a sheet fecha e ao campo quando a busca é limpa
/// (só com VoiceOver ligado).
public struct ExplorarView: View {
    @State private var viewModel: ExplorarViewModel
    /// Texto do campo (local: o ViewModel recebe cada mudança por `digitou`).
    @State private var texto = ""
    @FocusState private var campoFocado: Bool
    @AccessibilityFocusState private var foco: Alvo?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverLigado

    /// Elementos que recebem o foco de volta (a11y-nativo §4).
    enum Alvo: Hashable {
        case busca
        case mudarUF
    }

    public init(viewModel: ExplorarViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cabecalho(state)
                Group {
                    if state.buscaAtiva {
                        resultados(state)
                    } else {
                        conteudo(state)
                    }
                }
                .padding(DSSpace.lg)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await viewModel.send(.puxouParaAtualizar) }
        // Raiz da aba: o h1 do conteúdo faz o papel do título; o título da barra só nomeia o Voltar das telas empilhadas.
        .navigationTitle(Text(verbatim: L10n.tr("explorar.titulo")))
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.send(.apareceu) }
        .onChange(of: texto) { _, novo in enviar(.digitou(novo)) }
        .onChange(of: state.termo) { _, novo in if novo != texto { texto = novo } }
        .sheet(
            isPresented: Binding(get: { viewModel.state.escolhendoUF }, set: { if !$0 { enviar(.fechouSeletorUF) } }),
            onDismiss: devolverFocoAoMudarUF
        ) {
            EscolherUFView(
                ufAtual: state.uf,
                escolher: { enviar(.escolheuUF($0)) },
                fechar: { enviar(.fechouSeletorUF) }
            )
        }
    }

    // MARK: - Cabeçalho

    private func cabecalho(_ state: ExplorarViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            SectionHeader(L10n.tr("explorar.titulo"), level: .h1)
                .accessibilityIdentifier("explorar_titulo")
            campoBusca
            linhaUF(state)
        }
        .padding(.horizontal, DSSpace.lg)
        .padding(.top, DSSpace.lg)
        .padding(.bottom, DSSpace.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            // `bg/surface` sobe por trás da status bar e do puxar para atualizar (só visual).
            Color.ds(DSColor.bgSurface)
                .frame(height: 2_000)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.ds(DSColor.lineBorder))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    private var campoBusca: some View {
        HStack(spacing: DSSpace.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.ds(DSColor.textMuted))
                .accessibilityHidden(true)
            TextField(text: $texto, prompt: Text(verbatim: L10n.tr("explorar.busca.placeholder"))
                .foregroundStyle(Color.ds(DSColor.textMuted))) {
                Text(verbatim: L10n.tr("explorar.busca.label"))
            }
            .dsFont(.body)
            .foregroundStyle(Color.ds(DSColor.textInk))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($campoFocado)
            .frame(minHeight: 48)
            .accessibilityLabel(Text(verbatim: L10n.tr("explorar.busca.label")))
            .accessibilityAddTraits(.isSearchField)
            .background(TracoDeCampoDeBusca().accessibilityHidden(true))
            .accessibilityIdentifier("explorar_busca")
            .accessibilityFocused($foco, equals: .busca)
            if !texto.isEmpty {
                Button(action: limpar) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                        .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: L10n.tr("explorar.busca.limpar")))
                .accessibilityIdentifier("explorar_busca_limpar")
            }
        }
        .padding(.leading, DSSpace.md)
        .padding(.trailing, texto.isEmpty ? DSSpace.md : 0)
        .frame(minHeight: 48)
        .background(Color.ds(DSColor.bgCanvas), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                .strokeBorder(Color.ds(DSColor.lineBorder))
        }
    }

    /// "Seu estado: Paraíba" (texto) e "Mudar estado" (botão): duas paradas.
    private func linhaUF(_ state: ExplorarViewModel.State) -> some View {
        AdaptiveStack(spacing: DSSpace.xs) {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.xs) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
                Text(verbatim: ExplorarTextos.linhaUF(state.uf))
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("explorar_uf")
            }
            Spacer(minLength: DSSpace.sm)
            Button { enviar(.tocouMudarUF) } label: {
                Text(verbatim: L10n.tr("explorar.uf.mudar"))
                    .dsFont(.label)
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: DSTouch.minimum, minHeight: DSTouch.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("explorar_mudar_uf")
            .accessibilityFocused($foco, equals: .mudarUF)
        }
    }

    // MARK: - Conteúdo normal

    private func conteudo(_ state: ExplorarViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.xl) {
            secaoBancada(state)
            cardEntenda
            secaoTemas
            secaoListas(state)
        }
    }

    private func secaoBancada(_ state: ExplorarViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            SectionHeader(L10n.tr("explorar.bancada.titulo"), level: .h2)
            SegmentedTabs(
                Casa.allCases.map { TabOption(id: $0, title: Self.tituloCasa($0), testID: "explorar_casa_\($0.rawValue)") },
                selection: Binding(get: { viewModel.state.casa }, set: { enviar(.tocouCasa($0)) }),
                accessibilityLabel: L10n.tr("explorar.casa.grupo")
            )
            if state.mostrandoDadosSalvos {
                avisoDadosSalvos
            }
            switch state.statusBancada {
            case .carregando:
                esqueletoBancada
            case .erro:
                erroBancada
            case .conteudo:
                if let bancada = state.bancada {
                    cardBancada(bancada)
                }
            }
        }
    }

    private func cardBancada(_ bancada: Bancada) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Overline e total lado a lado; quando não cabem (ou em tamanho de acessibilidade), um embaixo do outro,
            // sem quebrar a palavra do overline.
            AdaptiveStack(spacing: DSSpace.xs, verticalAlignment: .firstTextBaseline) {
                Text(verbatim: ExplorarTextos.grupo(bancada.casa).uppercased(with: Locale(identifier: "pt_BR")))
                    .dsFont(.overline)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DSSpace.sm)
                Text(verbatim: ExplorarTextos.total(bancada.total, uf: bancada.uf))
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.top, DSSpace.md)
            .padding(.bottom, DSSpace.xs)
            // Overline + total = um cabeçalho só: "Deputados federais, 12 da Paraíba".
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: ExplorarTextos.grupoLabel(bancada.casa, total: bancada.total, uf: bancada.uf)))
            .heading(.h3)
            .accessibilityIdentifier("explorar_grupo_titulo")

            let pessoas = viewModel.pessoasDoCard
            if pessoas.isEmpty {
                Text(verbatim: L10n.tr("explorar.bancada.vazia"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DSSpace.lg)
                    .padding(.vertical, DSSpace.md)
                    .accessibilityIdentifier("explorar_bancada_vazia")
            } else {
                ForEach(pessoas) { item in
                    LinhaPessoaExplorar(item: item, comUF: false, testID: "explorar_pessoa_\(item.id.rawValue)") {
                        enviar(.tocouPessoa(item.id, origem: .bancada))
                    }
                    DivisoriaDeLinha()
                }
                Button { enviar(.tocouVerTodos) } label: {
                    HStack(spacing: DSSpace.xs) {
                        Text(verbatim: ExplorarTextos.verTodos(bancada.casa, total: bancada.total, uf: bancada.uf))
                            .dsFont(.label)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .padding(.horizontal, DSSpace.lg)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("explorar_ver_todos")
            }
        }
        .cardExplorar()
    }

    private var esqueletoBancada: some View {
        SkeletonView(accessibilityLabel: L10n.tr("explorar.bancada.carregando")) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SkeletonBlock(width: 180, height: 14)
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: DSSpace.md) {
                        SkeletonBlock(width: 44, height: 44, cornerRadius: 22)
                        VStack(alignment: .leading, spacing: DSSpace.xs) {
                            SkeletonBlock(width: 160, height: 16)
                            SkeletonBlock(width: 120, height: 12)
                        }
                    }
                }
            }
            .padding(DSSpace.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardExplorar()
        }
        .accessibilityIdentifier("explorar_carregando")
    }

    private var erroBancada: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: L10n.tr("explorar.bancada.erro"))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("explorar_erro")
            PrimaryButton(L10n.tr("explorar.tentar_de_novo"), systemImage: "arrow.clockwise") { enviar(.tocouTentarDeNovo) }
                .accessibilityIdentifier("explorar_erro_tentar")
        }
        .padding(DSSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardExplorar()
    }

    private var avisoDadosSalvos: some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
            Image(systemName: "icloud.slash")
                .accessibilityHidden(true)
            Text(verbatim: L10n.tr("explorar.dados_salvos"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .dsFont(.caption)
        .foregroundStyle(Color.ds(DSColor.textBody))
        .padding(.horizontal, DSSpace.md)
        .padding(.vertical, DSSpace.sm)
        .background(Color.ds(DSColor.segmentTrack), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("explorar_dados_salvos")
    }

    // MARK: - Entenda, temas e listas

    /// Card tracejado: **um** botão com o título e o texto (o chevron é decorativo).
    private var cardEntenda: some View {
        Button { enviar(.tocouEntenda) } label: {
            HStack(alignment: .center, spacing: DSSpace.md) {
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    Text(verbatim: L10n.tr("explorar.entenda.titulo"))
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: L10n.tr("explorar.entenda.texto"))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
            }
            .padding(DSSpace.lg)
            .frame(minHeight: DSTouch.minimum)
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.graphNeutral), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: L10n.tr("explorar.entenda.label \(L10n.tr("explorar.entenda.titulo")) \(L10n.tr("explorar.entenda.texto"))")))
        .accessibilityIdentifier("explorar_entenda")
    }

    private var secaoTemas: some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            SectionHeader(L10n.tr("explorar.temas.titulo"), level: .h2)
            AdaptiveGrid(columns: 2, spacing: DSSpace.sm) {
                ForEach(Array(TemaExplorar.todos.enumerated()), id: \.element.id) { indice, tema in
                    cardTema(tema, cor: Self.corDoTema(indice))
                }
            }
        }
    }

    private func cardTema(_ tema: TemaExplorar, cor: ColorToken) -> some View {
        Button { enviar(.tocouTema(tema)) } label: {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(verbatim: tema.nome)
                    .dsFont(.cardTitle)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                Text(verbatim: tema.info)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(DSSpace.md)
            .padding(.leading, DSSpace.xs)
            .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
            .overlay(alignment: .leading) {
                // Borda esquerda colorida: decorativa (o nome do tema basta, cor nunca sozinha).
                Rectangle()
                    .fill(Color.ds(cor))
                    .frame(width: 4)
                    .accessibilityHidden(true)
            }
            .cardExplorar()
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: tema.label))
        .accessibilityIdentifier("explorar_tema_\(tema.slug)")
    }

    private func secaoListas(_ state: ExplorarViewModel.State) -> some View {
        let listas = ListaExplorar.todas(uf: state.uf)
        return VStack(alignment: .leading, spacing: DSSpace.md) {
            SectionHeader(L10n.tr("explorar.listas.titulo"), level: .h2)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(listas.enumerated()), id: \.element.id) { indice, lista in
                    if indice > 0 { DivisoriaDeLinha() }
                    linhaLista(lista)
                }
            }
            .cardExplorar()
            Text(verbatim: L10n.tr("explorar.listas.nota"))
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("explorar_listas_nota")
        }
    }

    private func linhaLista(_ lista: ListaExplorar) -> some View {
        Button { enviar(.tocouLista(lista)) } label: {
            HStack(spacing: DSSpace.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: lista.titulo)
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: lista.fonte)
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.md)
            .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: lista.label))
        .accessibilityIdentifier("explorar_lista_\(lista.slug)")
    }

    // MARK: - Resultados da busca

    private func resultados(_ state: ExplorarViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            VisuallyHiddenHeading(L10n.tr("explorar.busca.titulo_resultados"), level: .h2)
            switch state.busca {
            case .inativa:
                EmptyView()
            case .buscando:
                HStack(spacing: DSSpace.sm) {
                    ProgressView()
                    Text(verbatim: L10n.tr("explorar.busca.buscando"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                }
                .frame(maxWidth: .infinity, minHeight: DSTouch.minimum, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: L10n.tr("explorar.busca.buscando")))
                .accessibilityIdentifier("busca_buscando")
            case .resultados(let itens) where itens.isEmpty:
                Text(verbatim: ExplorarTextos.semResultado(ExplorarViewModel.termoValido(state.termo)))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("busca_vazio")
            case .resultados(let itens):
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(itens.enumerated()), id: \.element.id) { indice, item in
                        if indice > 0 { DivisoriaDeLinha() }
                        LinhaPessoaExplorar(item: item, comUF: true, testID: "busca_resultado_\(item.id.rawValue)") {
                            enviar(.tocouPessoa(item.id, origem: .busca))
                        }
                    }
                }
                .cardExplorar()
            case .erro:
                VStack(alignment: .leading, spacing: DSSpace.md) {
                    Text(verbatim: L10n.tr("explorar.busca.erro"))
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("busca_erro")
                    SecondaryButton(L10n.tr("explorar.tentar_de_novo"), systemImage: "arrow.clockwise") {
                        enviar(.tocouTentarDeNovoBusca)
                    }
                    .accessibilityIdentifier("busca_erro_tentar")
                }
            }
        }
    }

    // MARK: - Apoio

    private func enviar(_ action: ExplorarViewModel.Action) {
        Task { await viewModel.send(action) }
    }

    /// "Limpar busca": esvazia o campo e devolve o foco a ele (teclado; e o do VoiceOver, se ligado).
    private func limpar() {
        texto = ""
        enviar(.limpouBusca)
        campoFocado = true
        if voiceOverLigado {
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                foco = .busca
            }
        }
    }

    /// Sheet "Seu estado" fechou (escolha, Fechar ou gesto): foco volta ao "Mudar estado", que é o gatilho (a11y §4).
    private func devolverFocoAoMudarUF() {
        guard voiceOverLigado else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            foco = .mudarUF
        }
    }

    static func tituloCasa(_ casa: Casa) -> String {
        switch casa {
        case .camara: L10n.tr("explorar.casa.camara")
        case .senado: L10n.tr("explorar.casa.senado")
        }
    }

    /// Cor da borda de cada tema, na ordem do protótipo (decorativa; tokens com versão escura).
    static func corDoTema(_ indice: Int) -> ColorToken {
        let cores = [DSColor.accent, DSColor.avatarInk, DSColor.signalNao, DSColor.signalGasto, DSColor.graphNeutral, DSColor.textInk]
        return cores[indice % cores.count]
    }
}
