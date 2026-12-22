import DesignSystem
import Domain
import Routing
import SwiftUI

/// Perfil de um parlamentar (telas/01-perfil.md). View burra: lê `viewModel.state` e manda ações.
///
/// Acessibilidade (a11y-nativo.md): primeiro foco = Voltar (sem foco forçado no título); nome = h1,
/// seções = h2, títulos dos posts = h3; uma parada por unidade de sentido; decorativos fora da árvore;
/// estados na semântica; foco devolvido ao gatilho quando a sheet fecha (só com VoiceOver ligado).
public struct PerfilView: View {
    /// Pessoa desta tela (a factory e os testes conferem o destino por aqui).
    public let pessoaID: Pessoa.ID
    /// Seção com que a tela abriu (`.dinheiro` pelo deep link `…/perfil/{id}/dinheiro`).
    public let secaoInicial: PerfilSecao
    @State private var viewModel: PerfilViewModel
    @AccessibilityFocusState private var foco: Gatilho?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverLigado
    /// A capa já rolou para trás da status bar: a área dela ganha fundo (BUG-007).
    @State private var capaFora = false

    /// Altura da capa abaixo da área da status bar.
    static let alturaCapa: CGFloat = 150

    /// Com a capa inteira acima do topo seguro, o conteúdo começaria a passar por baixo do relógio.
    static func capaSaiuDaTela(deslocamento: CGFloat) -> Bool {
        deslocamento >= alturaCapa
    }

    /// Botões que abrem sheet e recebem o foco de volta.
    enum Gatilho: Hashable {
        case alertas
        case compartilhar
    }

    public init(viewModel: PerfilViewModel) {
        pessoaID = viewModel.pessoaID
        secaoInicial = viewModel.state.secao
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        GeometryReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let pessoa = state.pessoa {
                        cabecalho(pessoa, state, topo: proxy.safeAreaInsets.top)
                        conteudo(pessoa, state)
                    } else if let erro = state.erro {
                        capa(state, topo: proxy.safeAreaInsets.top)
                        tituloOculto
                        erroSemCache(erro)
                    } else {
                        capa(state, topo: proxy.safeAreaInsets.top)
                        tituloOculto
                        esqueleto
                    }
                }
            }
            // Contêiner com id próprio (D-16); os filhos mantêm os ids deles.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("perfil_lista")
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: Bool.self) { geometria in
                Self.capaSaiuDaTela(deslocamento: geometria.contentOffset.y + geometria.contentInsets.top)
            } action: { _, fora in
                capaFora = fora
            }
            .refreshable { await viewModel.send(.puxouParaAtualizar) }
        }
        // Enquanto a capa aparece, ela vai por trás da status bar; quando sai, a faixa da status bar ganha
        // `bg/canvas` (claro/escuro pelo token) e o conteúdo não aparece por baixo do relógio. Só visual.
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .background(Color.ds(DSColor.bgCanvas).opacity(capaFora ? 1 : 0), ignoresSafeAreaEdges: .top)
                .animation(.easeInOut(duration: 0.15), value: capaFora)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(Color.ds(DSColor.bgCanvas))
        // A capa faz o papel da barra; o gesto de voltar continua só nesta pilha (DesignSystem/VoltarComGesto).
        .toolbar(.hidden, for: .navigationBar)
        .voltarComGesto()
        // Sem o Voltar do sistema: o gesto Z do VoiceOver (escape) também volta.
        .accessibilityAction(.escape) { enviar(.tocouVoltar) }
        .task { await viewModel.send(.apareceu) }
        .onChange(of: viewModel.sheetAberta) { anterior, atual in
            devolverFoco(fechou: anterior, aberta: atual)
        }
    }

    // MARK: - Capa

    private func capa(_ state: PerfilViewModel.State, topo: CGFloat) -> some View {
        ZStack(alignment: .top) {
            CapaListrada(topo: topo)
                .frame(height: Self.alturaCapa + topo)
            HStack {
                CircleIconButton(systemImage: "arrow.left", accessibilityLabel: L10n.tr("perfil.voltar")) {
                    enviar(.tocouVoltar)
                }
                .accessibilityIdentifier("perfil_voltar")
                Spacer(minLength: DSSpace.md)
                // Sem pessoa (carregando, erro) não há o que compartilhar (D-16).
                if state.pessoa != nil {
                    CircleIconButton(systemImage: "square.and.arrow.up", accessibilityLabel: PerfilTextos.compartilharLabel(state.pessoa)) {
                        enviar(.tocouCompartilhar)
                    }
                    .accessibilityIdentifier("perfil_compartilhar")
                    .accessibilityFocused($foco, equals: .compartilhar)
                }
            }
            .padding(.horizontal, DSSpace.md)
            .padding(.top, topo + DSSpace.sm)
        }
    }

    // MARK: - Conteúdo

    /// Painel do cabeçalho (`bg/surface` com linha `line/border` embaixo, como no protótipo): capa, avatar,
    /// nome, subtítulo, chips, aviso e Seguir/Alertas. Chips e o botão secundário (`bg/canvas`) precisam deste
    /// fundo para ter contorno. O painel é só visual: não vira elemento de acessibilidade.
    private func cabecalho(_ pessoa: Pessoa, _ state: PerfilViewModel.State, topo: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            capa(state, topo: topo)
            identificacao(pessoa, state)
                .padding(.horizontal, DSSpace.lg)
        }
        .padding(.bottom, DSSpace.lg)
        .background(Color.ds(DSColor.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.ds(DSColor.lineBorder))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    private func identificacao(_ pessoa: Pessoa, _ state: PerfilViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            InitialsAvatar(pessoa.iniciais, size: 96, borderWidth: 4)
                .padding(.top, -48)

            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(verbatim: pessoa.nome)
                    .dsFont(.title)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                    .fixedSize(horizontal: false, vertical: true)
                    .heading(.h1)
                    .accessibilityIdentifier("perfil_nome")
                Text(verbatim: PerfilTextos.subtitulo(pessoa))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: PerfilTextos.subtituloFalado(pessoa)))
            }

            StatusChipsGroup(PerfilTextos.chips(pessoa))

            if state.mostrandoDadosSalvos {
                avisoDadosSalvos
            }

            AdaptiveStack(spacing: DSSpace.sm) {
                ToggleButton(.seguir(nome: pessoa.nome), isOn: state.seguindo) { enviar(.tocouSeguir) }
                    .accessibilityIdentifier("perfil_seguir")
                if state.mostraAlertas {
                    SecondaryButton(L10n.tr("perfil.alertas"), systemImage: "bell") { enviar(.tocouAlertas) }
                        .accessibilityIdentifier("perfil_alertas")
                        .accessibilityFocused($foco, equals: .alertas)
                }
            }
            .padding(.top, DSSpace.xs)
        }
    }

    /// Abaixo do painel, sobre `bg/canvas`, com margem lateral de 12 (protótipo).
    @ViewBuilder
    private func conteudo(_ pessoa: Pessoa, _ state: PerfilViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            if state.mostraEmNumeros {
                SegmentedTabs(
                    PerfilViewModel.Segmento.allCases.map {
                        TabOption(id: $0, title: PerfilTextos.titulo($0), testID: Self.testID($0))
                    },
                    selection: Binding(get: { state.segmento }, set: { enviar(.tocouSegmento($0)) }),
                    accessibilityLabel: L10n.tr("perfil.segmento.grupo")
                )
            }

            switch state.mostraEmNumeros ? state.segmento : .resumo {
            case .resumo: PerfilResumo(resumo: pessoa.resumo)
            case .emNumeros: PerfilEmNumeros(pessoa: pessoa)
            }

            SectionTabs(
                PerfilViewModel.Secao.allCases.map {
                    TabOption(id: $0, title: PerfilTextos.titulo($0), testID: "perfil_secao_\($0.rawValue)")
                },
                selection: Binding(get: { state.secao }, set: { enviar(.tocouSecao($0)) }),
                accessibilityLabel: L10n.tr("perfil.secao.grupo")
            )
            .padding(.top, DSSpace.md)
        }
        .padding(.horizontal, DSSpace.md)
        .padding(.top, DSSpace.md)

        secao(state)
            .padding(.horizontal, DSSpace.md)
            .padding(.top, DSSpace.md)
            .padding(.bottom, DSSpace.xl)
    }

    @ViewBuilder
    private func secao(_ state: PerfilViewModel.State) -> some View {
        if state.secao == .posts {
            // Preguiçosa: cada card só aparece (e pede a próxima página) quando chega perto da tela.
            LazyVStack(alignment: .leading, spacing: DSSpace.sm) {
                ForEach(state.posts) { post in
                    PostCard(PostCardModel(post, mostraExplicacao: state.mostraExplicacao)) {
                        enviar(.tocouPost(post.id))
                    }
                    .onAppear { enviar(.chegouPerto(post.id)) }
                }
                ListFooter(Self.rodape(state.paginacao), texts: Self.rodapeTextos(state.paginacao)) { enviar(.tocouTentarDeNovoPagina) }
            }
            // "Posts" é h2 só para o leitor de tela, como no protótipo (D-15).
            .visuallyHiddenHeading(PerfilTextos.titulo(PerfilViewModel.Secao.posts))
        } else if state.secao == .dinheiro, state.mostraDinheiro, let dinheiro = viewModel.dinheiro {
            // Seção Dinheiro (telas/02-dinheiro.md): dentro do Perfil, no lugar da lista.
            DinheiroView(viewModel: dinheiro, cargo: state.pessoa?.cargo, avisoDoPerfilVisivel: state.mostrandoDadosSalvos)
        } else {
            VStack(alignment: .leading, spacing: DSSpace.sm) {
                SectionHeader(PerfilTextos.titulo(state.secao), level: .h2)
                Text(verbatim: L10n.tr("perfil.secao.em_breve"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var avisoDadosSalvos: some View {
        HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
            Image(systemName: "icloud.slash")
                .accessibilityHidden(true)
            Text(verbatim: L10n.tr("perfil.dados_salvos"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .dsFont(.caption)
        .foregroundStyle(Color.ds(DSColor.textBody))
        .padding(.horizontal, DSSpace.md)
        .padding(.vertical, DSSpace.sm)
        .background(Color.ds(DSColor.segmentTrack), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("perfil_dados_salvos")
    }

    // MARK: - Estados sem perfil

    /// h1 "Perfil" só para o leitor nos estados sem nome (carregando, erro): a tela diz o que é (D-16).
    private var tituloOculto: some View {
        VisuallyHiddenHeading(L10n.tr("perfil.titulo_tela"), level: .h1)
            .accessibilityIdentifier("perfil_titulo")
    }

    private var esqueleto: some View {
        SkeletonView(accessibilityLabel: L10n.tr("perfil.carregando")) {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SkeletonBlock(width: 96, height: 96, cornerRadius: 48)
                    .padding(.top, -48)
                SkeletonBlock(width: 220, height: 30)
                SkeletonBlock(width: 260, height: 18)
                SkeletonBlock(height: 28, cornerRadius: DSRadius.md)
                SkeletonBlock(height: DSTouch.minimum, cornerRadius: DSRadius.md)
                SkeletonBlock(height: 120, cornerRadius: DSRadius.card)
            }
            .padding(.horizontal, DSSpace.lg)
        }
        .accessibilityIdentifier("perfil_carregando")
    }

    private func erroSemCache(_ erro: AppError) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.md) {
            Text(verbatim: PerfilTextos.mensagem(erro))
                .dsFont(.body)
                .foregroundStyle(Color.ds(DSColor.textInk))
                .fixedSize(horizontal: false, vertical: true)
                // O h1 da tela é o "Perfil" oculto logo acima; o motivo é texto (e é anunciado na transição).
                .accessibilityIdentifier("perfil_erro")
            if erro.permiteTentarDeNovo {
                PrimaryButton(L10n.tr("perfil.tentar_de_novo"), systemImage: "arrow.clockwise") { enviar(.tocouTentarDeNovo) }
                    .accessibilityIdentifier("perfil_erro_tentar")
            }
        }
        .padding(DSSpace.lg)
    }

    // MARK: - Apoio

    private func enviar(_ action: PerfilViewModel.Action) {
        Task { await viewModel.send(action) }
    }

    /// Devolve o foco ao botão que abriu a sheet (a11y-nativo §4), depois da animação de saída.
    private func devolverFoco(fechou anterior: Sheet?, aberta atual: Sheet?) {
        guard atual == nil, voiceOverLigado, let gatilho = Self.gatilho(de: anterior, pessoa: pessoaID) else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            foco = gatilho
        }
    }

    static func gatilho(de sheet: Sheet?, pessoa: Pessoa.ID) -> Gatilho? {
        switch sheet {
        case .alertas(let id) where id == pessoa: .alertas
        case .compartilharPerfil(let id) where id == pessoa: .compartilhar
        default: nil
        }
    }

    static func testID(_ segmento: PerfilViewModel.Segmento) -> String {
        switch segmento {
        case .resumo: "perfil_segmento_resumo"
        case .emNumeros: "perfil_segmento_numeros"
        }
    }

    static func rodapeTextos(_ status: StatusPagina) -> ListFooterTexts {
        if case .erro(_, primeiraPagina: true) = status { return .postsPrimeiraPagina }
        return .posts
    }

    /// Rodapé da lista a partir da situação da paginação (mesmo mapeamento do Android).
    static func rodape(_ status: StatusPagina) -> ListFooterState {
        switch status {
        case .ocioso: .ocioso
        case .carregandoPrimeira, .carregandoMais: .carregando
        case .erro: .erro
        case .fim: .fim
        }
    }
}

// MARK: - Partes

/// Capa `accent` com listras diagonais sutis. Decorativa.
///
/// B5: no tema escuro o `accent` é claro (#7B9BFF) e os ícones da status bar são brancos; uma faixa escura em
/// degradê atrás da status bar (só no escuro) devolve o contraste. O resto da capa, onde o avatar encosta, não muda.
struct CapaListrada: View {
    /// Altura da área da status bar (topo seguro).
    var topo: CGFloat = 0
    @Environment(\.colorScheme) private var esquema

    /// Opacidade do preto no alto da capa, no tema escuro.
    static let opacidadeFaixaEscura = 0.5

    var body: some View {
        listras
            .overlay(alignment: .top) {
                if esquema == .dark, topo > 0 {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(Self.opacidadeFaixaEscura), location: 0),
                            .init(color: .black.opacity(Self.opacidadeFaixaEscura), location: 0.6),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topo + DSSpace.lg)
                }
            }
            .accessibilityHidden(true)
    }

    private var listras: some View {
        Canvas { context, size in
            let passo: CGFloat = 18
            var caminho = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                caminho.move(to: CGPoint(x: x, y: size.height))
                caminho.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += passo
            }
            context.stroke(caminho, with: .color(.white.opacity(0.08)), lineWidth: 2)
        }
        .background(Color.ds(DSColor.accent))
        .accessibilityHidden(true)
    }
}

/// Segmento "Resumo": h2 + grade 2×2 de cards (1 coluna em tamanho de acessibilidade).
/// Card sem dado some; sem nenhum card, só o aviso (D-39).
struct PerfilResumo: View {
    let resumo: ResumoMandato?

    var body: some View {
        let stats = PerfilTextos.stats(resumo)
        if let resumo, !stats.isEmpty {
            // h2 só para o leitor de tela, como no protótipo (D-15).
            AdaptiveGrid {
                ForEach(stats, id: \.chave) { stat in
                    StatCard(value: stat.valor, caption: stat.legenda, accessibilityLabel: stat.label)
                        .accessibilityIdentifier("perfil_stat_\(stat.chave)")
                }
            }
            .visuallyHiddenHeading(PerfilTextos.tituloResumo(resumo))
        } else {
            NumerosIndisponiveis()
        }
    }
}

/// Segmento "Em números": card escuro mono com a grade de presença e as linhas chave/valor.
/// Item sem dado some; sem grade e sem linhas, só o aviso (as fontes sozinhas não contam, D-39).
struct PerfilEmNumeros: View {
    let pessoa: Pessoa

    var body: some View {
        let presencas = PerfilTextos.presencas(pessoa)
        let linhas = PerfilTextos.linhas(pessoa)
        let fontes = pessoa.numeros?.fontes ?? []
        if presencas == nil, linhas.isEmpty {
            NumerosIndisponiveis()
        } else {
            // h2 só para o leitor de tela (D-15). O overline da presença é visual e fica dentro da imagem da
            // grade: não é cabeçalho.
            VStack(alignment: .leading, spacing: DSSpace.sm) {
                DataCard {
                    if let presencas {
                        PresenceGrid(presencas, titulo: PerfilTextos.tituloPresenca(presencas))
                            .accessibilityIdentifier("perfil_presenca")
                            .padding(.bottom, DSSpace.sm)
                    }
                    ForEach(linhas, id: \.chave) { linha in
                        // Sem a grade em cima, a primeira linha não tem do que se separar.
                        DataRow(
                            key: linha.chave, value: linha.valor, accessibilityLabel: linha.label,
                            showDivider: presencas != nil || linha != linhas.first
                        )
                    }
                    if !fontes.isEmpty {
                        DataCardFooter(PerfilTextos.fontes(fontes), accessibilityLabel: PerfilTextos.fontesFaladas(fontes))
                            .padding(.top, DSSpace.sm)
                    }
                }
            }
            .visuallyHiddenHeading(PerfilTextos.tituloNumeros)
        }
    }
}

/// "Ainda não temos estes números.": o segmento inteiro sem dado (D-39). Uma parada, sem título e sem anúncio.
struct NumerosIndisponiveis: View {
    var body: some View {
        Text(verbatim: PerfilTextos.numerosIndisponiveis)
            .dsFont(.body)
            .foregroundStyle(Color.ds(DSColor.textBody))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("perfil_numeros_indisponiveis")
    }
}
