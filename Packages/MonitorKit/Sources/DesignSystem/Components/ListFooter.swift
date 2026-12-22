import SwiftUI

/// Estado do rodapé de uma lista paginada.
public enum ListFooterState: Sendable, Equatable {
    /// Nada a mostrar (ainda há páginas, nenhuma carregando).
    case ocioso
    /// Próxima página a caminho.
    case carregando
    /// A próxima página falhou: botão "Tentar de novo".
    case erro
    /// Não há mais páginas.
    case fim
}

/// Textos do rodapé; o padrão é o da lista de posts.
public struct ListFooterTexts: Sendable, Equatable {
    public let carregando: String
    public let erro: String
    public let tentarDeNovo: String
    public let fim: String

    public init(carregando: String, erro: String, tentarDeNovo: String, fim: String) {
        self.carregando = carregando
        self.erro = erro
        self.tentarDeNovo = tentarDeNovo
        self.fim = fim
    }

    public static var posts: ListFooterTexts {
        ListFooterTexts(
            carregando: L10n.tr("lista.posts.carregando"),
            erro: L10n.tr("lista.posts.erro"),
            tentarDeNovo: L10n.tr("acao.tentar_de_novo"),
            fim: L10n.tr("lista.posts.fim")
        )
    }

    /// Erro da primeira página: ainda não há posts na tela, então não fala em "mais posts" (igual ao Android).
    public static var postsPrimeiraPagina: ListFooterTexts {
        let base = posts
        return ListFooterTexts(
            carregando: base.carregando,
            erro: L10n.tr("lista.posts.erro_primeira"),
            tentarDeNovo: base.tentarDeNovo,
            fim: base.fim
        )
    }
}

/// Rodapé de lista paginada (a11y-nativo §9): o carregamento da próxima página **não rouba foco nem anuncia**;
/// erro de página tem "Tentar de novo" focável no fim da lista (`<prefixo>_erro_tentar`); fim = `<prefixo>_fim`.
public struct ListFooter: View {
    private let state: ListFooterState
    private let texts: ListFooterTexts
    private let testIDPrefix: String
    private let onRetry: () -> Void

    /// - Parameter testIDPrefix: prefixo dos identificadores (`lista` nos posts, `bancada` na lista da bancada).
    public init(_ state: ListFooterState, texts: ListFooterTexts = .posts, testIDPrefix: String = "lista", onRetry: @escaping () -> Void) {
        self.state = state
        self.texts = texts
        self.testIDPrefix = testIDPrefix
        self.onRetry = onRetry
    }

    public var body: some View {
        Group {
            switch state {
            case .ocioso:
                Color.clear.frame(height: 1).accessibilityHidden(true)
            case .carregando:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: DSTouch.minimum)
                    .accessibilityLabel(Text(verbatim: texts.carregando))
                    .accessibilityIdentifier("\(testIDPrefix)_carregando")
            case .erro:
                VStack(spacing: DSSpace.sm) {
                    Text(verbatim: texts.erro)
                        .dsFont(.body)
                        .foregroundStyle(Color.ds(DSColor.textBody))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    SecondaryButton(texts.tentarDeNovo, systemImage: "arrow.clockwise", action: onRetry)
                        .accessibilityIdentifier("\(testIDPrefix)_erro_tentar")
                }
            case .fim:
                Text(verbatim: texts.fim)
                    .dsFont(.caption)
                    .foregroundStyle(Color.ds(DSColor.textMuted))
                    .frame(maxWidth: .infinity, minHeight: DSTouch.minimum)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("\(testIDPrefix)_fim")
            }
        }
        .padding(.vertical, DSSpace.sm)
    }
}

#Preview("Rodapé de lista") {
    VStack(spacing: DSSpace.lg) {
        ListFooter(.carregando) {}
        ListFooter(.erro) {}
        ListFooter(.fim) {}
    }
    .padding()
    .background(Color.ds(DSColor.bgCanvas))
}
