import DesignSystem
import Domain
import Observation
import SwiftUI

/// Tela do post (placeholder desta entrega): título do post como h1 e "Explicação em breve".
@MainActor @Observable
public final class PostViewModel {
    public struct State: Equatable {
        /// `nil` enquanto carrega ou quando o post não está salvo no aparelho.
        public var titulo: String?
        public var carregou = false
    }

    public enum Action: Sendable, Equatable {
        case apareceu
    }

    public let postID: Post.ID
    public private(set) var state = State()
    @ObservationIgnored private let repository: any PostsRepository

    public init(postID: Post.ID, repository: any PostsRepository) {
        self.postID = postID
        self.repository = repository
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            guard !state.carregou else { return }
            let post = await repository.postSalvo(postID)
            state = State(titulo: post?.titulo, carregou: true)
        }
    }
}

public struct PostView: View {
    public let postID: Post.ID
    @State private var viewModel: PostViewModel

    public init(viewModel: PostViewModel) {
        postID = viewModel.postID
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.md) {
                SectionHeader(viewModel.state.titulo ?? L10n.tr("post.titulo.padrao"), level: .h1)
                    .accessibilityIdentifier("post_titulo")
                Text(verbatim: L10n.tr("post.em_breve"))
                    .dsFont(.body)
                    .foregroundStyle(Color.ds(DSColor.textBody))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DSSpace.lg)
        }
        .background(Color.ds(DSColor.bgCanvas))
        .navigationTitle(Text(verbatim: L10n.tr("post.titulo.padrao")))
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.send(.apareceu) }
    }
}
