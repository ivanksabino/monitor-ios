import DesignSystem
import Domain

extension PostCardModel {
    /// Post do domínio no formato do card do DesignSystem (o DS não conhece o Domain).
    /// - Parameter mostraExplicacao: flag `explicacao_do_post`; desligada, o link "Ver explicação" some.
    init(_ post: Post, mostraExplicacao: Bool = true) {
        self.init(
            id: post.id.rawValue,
            tipo: PostTipo(post.tipo),
            publicadoEm: post.publicadoEm,
            titulo: post.titulo,
            corpo: post.corpo,
            blocos: post.blocos.map(PostBloco.init),
            temExplicacao: post.temExplicacao && mostraExplicacao
        )
    }
}

extension PostTipo {
    init(_ tipo: Post.Tipo) {
        switch tipo {
        case .apresentou: self = .apresentou
        case .votou: self = .votou
        case .gastou: self = .gastou
        case .discursou: self = .discursou
        case .desconhecido(let valor): self = .desconhecido(valor)
        }
    }
}

extension PostBloco {
    init(_ bloco: Post.Bloco) {
        switch bloco {
        case let .placar(sim, nao, abstencao): self = .placar(sim: sim, nao: nao, abstencao: abstencao)
        case let .valorDestaque(valor, rotulo): self = .valorDestaque(centavos: valor.centavos, rotulo: rotulo)
        case let .fonte(texto, url): self = .fonte(texto: texto, url: url)
        }
    }
}
