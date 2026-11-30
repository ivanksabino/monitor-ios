import APIClient
import Domain
import Foundation

// Mapeamento da aba Entenda: DTO (APIClient) → entidade (Domain).

extension Entenda {
    /// Esfera ou poder com valor desconhecido é pulado (a tela só sabe desenhar os do contrato). O bloco de tipo
    /// desconhecido **fica** como `.desconhecido` (como o `Post.Tipo`): quem decide ignorá-lo é a tela.
    /// Link com destino desconhecido também fica (`LinkPoder.Destino.desconhecido`), e a tela o esconde.
    public init(dto: EntendaDTO) {
        let esferas = dto.esferas.compactMap { esfera -> ConteudoEsfera? in
            guard let tipo = Esfera(rawValue: esfera.esfera) else { return nil }
            return ConteudoEsfera(
                esfera: tipo,
                onde: esfera.onde,
                nota: esfera.nota,
                poderes: esfera.poderes.compactMap(ConteudoPoder.init(dto:)),
                mito: esfera.mito.map { Mito(pergunta: $0.pergunta, resposta: $0.resposta) }
            )
        }
        self.init(
            esferas: esferas,
            leituras: dto.leituras.map { LeituraResumo(id: $0.id, titulo: $0.titulo) },
            atualizadoEm: dto.atualizadoEm
        )
    }
}

extension ConteudoPoder {
    init?(dto: EntendaDTO.PoderDTO) {
        guard let poder = Poder(rawValue: dto.poder) else { return nil }
        self.init(
            poder: poder,
            nome: dto.nome,
            quem: dto.quem,
            existe: dto.existe,
            blocos: dto.blocos.map { BlocoPoder(tipo: .init(texto: $0.tipo), texto: $0.texto) },
            link: dto.link.map { LinkPoder(destino: .init(texto: $0.destino), texto: $0.texto) }
        )
    }
}

extension Leitura {
    /// Bloco de tipo desconhecido é descartado (`api.md`: "desconhecido ignorado"). `id` vem da rota quando a
    /// resposta não traz. URL inválida vira fonte sem link (só o texto).
    public init(dto: LeituraDTO, id: String) {
        self.init(
            id: dto.id ?? id,
            titulo: dto.titulo,
            atualizadoEm: dto.atualizadoEm,
            blocos: dto.blocos.compactMap { bloco -> Bloco? in
                switch bloco.tipo {
                case "titulo": .titulo(bloco.texto)
                case "item": .item(bloco.texto)
                case "paragrafo": .paragrafo(bloco.texto)
                default: nil
                }
            },
            fontes: dto.fontes.map { Fonte(texto: $0.texto, url: $0.url.flatMap(Leitura.urlExterna)) }
        )
    }

    /// Só `http`/`https` abrem no navegador; o resto (ou texto inválido) vira `nil`.
    static func urlExterna(_ texto: String) -> URL? {
        guard let url = URL(string: texto), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            return nil
        }
        return url
    }
}
