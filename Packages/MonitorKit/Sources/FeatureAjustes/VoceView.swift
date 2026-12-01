import DesignSystem
import Domain
import SwiftUI

/// Aba Você (telas/05-voce.md). View burra: lê `viewModel.state` e manda ações.
///
/// Acessibilidade (a11y-nativo.md): "Você" = h1 sem foco forçado; "Notificações", "Leitura", "Privacidade" e
/// "Sobre" = h2. Cartão "Sem conta" = um elemento de texto; "N pessoas que você segue" = um botão. Cada
/// interruptor é **um** nó com id, nome fixo (título + subtítulo), papel de interruptor e estado
/// (`accessibilityRepresentation` com o `Toggle` nativo); a linha inteira alterna. "Tema" = botão com o valor na
/// semântica; a sheet e o diálogo devolvem o foco ao botão que os abriu (só com VoiceOver). Ícones, chevrons e
/// divisórias fora da árvore. Em tamanho de acessibilidade, valor e interruptor descem para a linha de baixo.
public struct VoceView: View {
    @State private var viewModel: VoceViewModel
    @AccessibilityFocusState private var foco: Alvo?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverLigado

    /// Elementos que recebem o foco de volta (a11y-nativo §4).
    enum Alvo: Hashable {
        case tema
        case apagar
    }

    public init(viewModel: VoceViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        let state = viewModel.state
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.xl) {
                SectionHeader(L10n.tr("voce.titulo"), level: .h1)
                    .accessibilityIdentifier("voce_titulo")
                cartaoSemConta(seguindo: state.seguindo)
                notificacoes(state)
                leitura(state)
                privacidade
                sobre
                rodape
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.top, DSSpace.lg)
            .padding(.bottom, DSSpace.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.ds(DSColor.bgCanvas))
        // Raiz da aba: o h1 do conteúdo faz o papel do título; o título da barra só nomeia o Voltar da leitura.
        .navigationTitle(Text(verbatim: L10n.tr("voce.titulo")))
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.send(.apareceu) }
        .sheet(
            isPresented: Binding(get: { viewModel.state.escolhendoTema }, set: { if !$0 { enviar(.fechouSeletorTema) } }),
            onDismiss: { devolverFoco(.tema) }
        ) {
            EscolherTemaView(
                temaAtual: state.tema,
                escolher: { enviar(.escolheuTema($0)) },
                fechar: { enviar(.fechouSeletorTema) }
            )
            .presentationDetents([.medium, .large])
        }
        .alert(
            Text(verbatim: L10n.tr("voce.apagar.dialogo.titulo")),
            isPresented: Binding(get: { viewModel.state.confirmandoApagar }, set: { if !$0 { enviar(.cancelouApagar) } })
        ) {
            Button(role: .cancel) {
                enviar(.cancelouApagar)
                devolverFoco(.apagar)
            } label: {
                Text(verbatim: L10n.tr("voce.apagar.dialogo.cancelar"))
            }
            Button(role: .destructive) {
                enviar(.confirmouApagar)
                devolverFoco(.apagar)
            } label: {
                Text(verbatim: L10n.tr("voce.apagar.dialogo.apagar"))
            }
        } message: {
            Text(verbatim: L10n.tr("voce.apagar.dialogo.texto"))
        }
    }

    // MARK: - Cartão "Sem conta"

    private func cartaoSemConta(seguindo: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: DSSpace.md) {
                Image(systemName: "person.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.ds(DSColor.accent))
                    .frame(width: 48, height: 48)
                    .background(Color.ds(DSColor.segmentTrack), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    Text(verbatim: L10n.tr("voce.conta.titulo"))
                        .dsFont(.label)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: L10n.tr("voce.conta.texto"))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("voce_conta")
            }
            .padding(DSSpace.lg)
            if let seguindo {
                DivisoriaVoce(recuo: 0)
                linhaSeguindo(seguindo)
            }
        }
        .cardVoce()
    }

    private func linhaSeguindo(_ total: Int) -> some View {
        Button { enviar(.tocouSeguindo) } label: {
            HStack(alignment: .center, spacing: DSSpace.sm) {
                HStack(alignment: .firstTextBaseline, spacing: DSSpace.sm) {
                    Text(verbatim: String(total))
                        .dsFont(.headline)
                        .foregroundStyle(Color.ds(DSColor.textInk))
                    Text(verbatim: VoceTextos.seguindoRotulo(total))
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: VoceTextos.seguindo(total)))
        .accessibilityIdentifier("voce_seguindo")
    }

    // MARK: - Notificações

    private func notificacoes(_ state: VoceViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            SectionHeader(L10n.tr("voce.notificacoes"), level: .h2, style: .overline)
                .accessibilityIdentifier("voce_notificacoes_titulo")
            Text(verbatim: L10n.tr("voce.notificacoes.nota"))
                .dsFont(.caption)
                .foregroundStyle(Color.ds(DSColor.textMuted))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("voce_notificacoes_nota")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(TipoNotificacao.allCases.enumerated()), id: \.element) { indice, tipo in
                    if indice > 0 { DivisoriaVoce() }
                    LinhaInterruptor(
                        titulo: VoceTextos.titulo(tipo),
                        subtitulo: VoceTextos.subtitulo(tipo),
                        nome: VoceTextos.nome(tipo),
                        ligado: Binding(
                            get: { viewModel.state.notificacao(tipo) },
                            set: { enviar(.alternouNotificacao(tipo, ligada: $0)) }
                        ),
                        testID: "voce_notif_\(tipo.rawValue)"
                    )
                }
            }
            .cardVoce()
        }
    }

    // MARK: - Leitura

    private func leitura(_ state: VoceViewModel.State) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            SectionHeader(L10n.tr("voce.leitura"), level: .h2, style: .overline)
                .accessibilityIdentifier("voce_leitura_titulo")
            VStack(alignment: .leading, spacing: 0) {
                LinhaComValor(titulo: L10n.tr("voce.tamanho_texto"), valor: L10n.tr("voce.tamanho_texto.valor"), chevron: false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: L10n.tr("voce.tamanho_texto.label")))
                    .accessibilityIdentifier("voce_tamanho_texto")
                DivisoriaVoce()
                LinhaInterruptor(
                    titulo: L10n.tr("voce.modo_dados"),
                    subtitulo: L10n.tr("voce.modo_dados.subtitulo"),
                    nome: L10n.tr("voce.modo_dados.label"),
                    ligado: Binding(get: { viewModel.state.modoDados }, set: { enviar(.alternouModoDados($0)) }),
                    testID: "voce_modo_dados"
                )
                DivisoriaVoce()
                Button { enviar(.tocouTema) } label: {
                    LinhaComValor(titulo: L10n.tr("voce.tema"), valor: VoceTextos.tema(state.tema), chevron: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: L10n.tr("voce.tema")))
                .accessibilityValue(Text(verbatim: VoceTextos.tema(state.tema)))
                .accessibilityIdentifier("voce_tema")
                .accessibilityFocused($foco, equals: .tema)
            }
            .cardVoce()
        }
    }

    // MARK: - Privacidade

    private var privacidade: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            SectionHeader(L10n.tr("voce.privacidade"), level: .h2, style: .overline)
                .accessibilityIdentifier("voce_privacidade_titulo")
            Button { enviar(.tocouApagar) } label: {
                HStack(alignment: .top, spacing: DSSpace.md) {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.ds(DSColor.textInk))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: DSSpace.xs) {
                        Text(verbatim: L10n.tr("voce.apagar"))
                            .dsFont(.label)
                            .foregroundStyle(Color.ds(DSColor.textInk))
                        Text(verbatim: L10n.tr("voce.apagar.subtitulo"))
                            .dsFont(.caption)
                            .foregroundStyle(Color.ds(DSColor.textMuted))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, DSSpace.lg)
                .padding(.vertical, DSSpace.md)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: L10n.tr("voce.apagar")))
            .accessibilityHint(Text(verbatim: L10n.tr("voce.apagar.subtitulo")))
            .accessibilityIdentifier("voce_apagar")
            .accessibilityFocused($foco, equals: .apagar)
            .cardVoce()
        }
    }

    // MARK: - Sobre

    private var sobre: some View {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
            SectionHeader(L10n.tr("voce.sobre"), level: .h2, style: .overline)
                .accessibilityIdentifier("voce_sobre_titulo")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(VoceViewModel.leiturasSobre.enumerated()), id: \.element) { indice, id in
                    if indice > 0 { DivisoriaVoce() }
                    Button { enviar(.tocouLeitura(id)) } label: {
                        LinhaComValor(titulo: VoceTextos.leitura(id), valor: nil, chevron: true)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: VoceTextos.leitura(id)))
                    .accessibilityIdentifier("voce_leitura_\(id)")
                }
            }
            .cardVoce()
        }
    }

    private var rodape: some View {
        Text(verbatim: VoceTextos.versao(viewModel.versao, build: viewModel.build))
            .dsFont(.caption)
            .foregroundStyle(Color.ds(DSColor.textMuted))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityLabel(Text(verbatim: VoceTextos.versaoFalada(viewModel.versao, build: viewModel.build)))
            .accessibilityIdentifier("voce_versao")
    }

    // MARK: - Apoio

    private func enviar(_ action: VoceViewModel.Action) {
        Task { await viewModel.send(action) }
    }

    /// Sheet ou diálogo fechou (escolha, Cancelar, Fechar ou gesto): o foco volta ao botão que abriu (a11y §4).
    /// O valor novo já está no nome antes do foco chegar.
    private func devolverFoco(_ alvo: Alvo) {
        guard voiceOverLigado else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            foco = alvo
        }
    }
}

// MARK: - Linhas

/// Linha de interruptor: título (15/600) + subtítulo (13) e o `Toggle` nativo à direita; a linha inteira alterna.
/// Para o leitor de tela é **um** nó: o `Toggle` do sistema (papel e estado ligado/desligado) com o nome fixo e o
/// id do contrato no mesmo elemento. Em tamanho de acessibilidade o interruptor desce para baixo do texto.
struct LinhaInterruptor: View {
    let titulo: String
    let subtitulo: String
    let nome: String
    @Binding var ligado: Bool
    let testID: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DSSpace.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: DSSpace.md))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: titulo)
                    .dsFont(.label)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                Text(verbatim: subtitulo)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            // O toque é da linha inteira (abaixo); o interruptor só desenha o estado.
            Toggle(isOn: $ligado) { Text(verbatim: nome) }
                .labelsHidden()
                .tint(Color.ds(DSColor.accent))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, DSSpace.lg)
        .padding(.vertical, DSSpace.md)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { ligado.toggle() }
        .accessibilityRepresentation {
            Toggle(isOn: $ligado) { Text(verbatim: nome) }
        }
        .accessibilityIdentifier(testID)
    }
}

/// Linha "Título ……… valor ›". Sem valor nem chevron, só o título. Em tamanho de acessibilidade o valor desce.
struct LinhaComValor: View {
    let titulo: String
    let valor: String?
    let chevron: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: DSSpace.sm) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: DSSpace.xs))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DSSpace.sm))
            layout {
                Text(verbatim: titulo)
                    .dsFont(.label)
                    .foregroundStyle(Color.ds(DSColor.textInk))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: DSSpace.sm) }
                if let valor {
                    Text(verbatim: valor)
                        .dsFont(.caption)
                        .foregroundStyle(Color.ds(DSColor.textMuted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron {
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, DSSpace.lg)
        .padding(.vertical, DSSpace.md)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }
}

/// Divisória entre linhas de um card (decorativa).
struct DivisoriaVoce: View {
    var recuo: CGFloat = DSSpace.lg

    var body: some View {
        Rectangle()
            .fill(Color.ds(DSColor.lineBorder))
            .frame(height: 1)
            .padding(.leading, recuo)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Card da aba Você: `bg/surface`, raio 16, borda `line/border`.
    func cardVoce() -> some View {
        background(Color.ds(DSColor.bgSurface), in: RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .strokeBorder(Color.ds(DSColor.lineBorder))
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
    }
}
