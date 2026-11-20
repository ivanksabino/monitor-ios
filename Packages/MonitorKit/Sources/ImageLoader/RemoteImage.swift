import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Carregador usado pelas `RemoteImage`. O App injeta o do `AppContainer`; previews e testes usam o padrão.
    @Entry public var imageLoader: ImageLoader = .shared
}

/// Imagem remota com o `ImageLoader` do ambiente.
///
/// - Ocupa o espaço que o pai der (dê um `.frame`); baixa no tamanho exibido × escala da tela.
/// - O download é ligado ao ciclo de vida da view (`.task(id:)`): sumiu da tela, cancela.
/// - **Acessibilidade**: sem `accessibilityLabel` a imagem é decorativa e sai da árvore
///   (a11y-nativo §8). Com label, vira um elemento de imagem.
/// - Respeita Reduzir movimento: sem a transição de opacidade quando ligado.
public struct RemoteImage<Placeholder: View>: View {
    private let url: URL?
    private let contentMode: ContentMode
    private let accessibilityLabel: String?
    private let placeholder: Placeholder

    @Environment(\.imageLoader) private var loader
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var size: CGSize = .zero
    @State private var loaded: Loaded?

    /// - Parameters:
    ///   - accessibilityLabel: descrição da imagem; `nil` = decorativa (fora da árvore de acessibilidade).
    public init(
        url: URL?,
        contentMode: ContentMode = .fill,
        accessibilityLabel: String? = nil,
        @ViewBuilder placeholder: () -> Placeholder
    ) {
        self.url = url
        self.contentMode = contentMode
        self.accessibilityLabel = accessibilityLabel
        self.placeholder = placeholder()
    }

    public var body: some View {
        Color.clear
            .overlay {
                // Mesma URL em outro tamanho continua visível até a nova chegar (sem piscar no resize).
                if let loaded, loaded.key.url == url {
                    Image(uiImage: loaded.image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(reduceMotion ? .identity : .opacity)
                } else {
                    placeholder
                }
            }
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .task(id: requestKey) { await load() }
            .modifier(RemoteImageAccessibility(label: accessibilityLabel))
    }

    /// Lado maior em pixels; `nil` enquanto a view não tem tamanho ou não tem URL.
    private var requestKey: RequestKey? {
        guard let url, size.width > 0, size.height > 0 else { return nil }
        return RequestKey(url: url, maxPixelSize: Self.maxPixelSize(for: size, scale: displayScale))
    }

    private func load() async {
        guard let key = requestKey else { return }
        if let cached = await loader.cachedImage(for: key.url, maxPixelSize: key.maxPixelSize) {
            loaded = Loaded(key: key, image: cached)
            return
        }
        guard let image = try? await loader.image(for: key.url, maxPixelSize: key.maxPixelSize, priority: .alta) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            loaded = Loaded(key: key, image: image)
        }
    }

    /// Tamanho pedido ao carregador: lado maior da view × escala, arredondado para cima.
    static func maxPixelSize(for size: CGSize, scale: CGFloat) -> Int {
        Int((max(size.width, size.height) * max(scale, 1)).rounded(.up))
    }

    private struct RequestKey: Hashable {
        let url: URL
        let maxPixelSize: Int
    }

    private struct Loaded {
        let key: RequestKey
        let image: UIImage
    }
}

extension RemoteImage where Placeholder == Color {
    /// Placeholder neutro (cinza do sistema).
    public init(url: URL?, contentMode: ContentMode = .fill, accessibilityLabel: String? = nil) {
        self.init(url: url, contentMode: contentMode, accessibilityLabel: accessibilityLabel) {
            Color(uiColor: .secondarySystemFill)
        }
    }
}

private struct RemoteImageAccessibility: ViewModifier {
    let label: String?

    func body(content: Content) -> some View {
        if let label {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityAddTraits(.isImage)
        } else {
            content.accessibilityHidden(true)
        }
    }
}
