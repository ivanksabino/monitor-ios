import Foundation

/// Tela onde um evento aconteceu (nome estável, independente do título visível).
public enum AnalyticsScreen: String, Sendable, Hashable, CaseIterable {
    case inicio
    case explorar
    case entenda
    case participe
    case voce
    case perfil
    case post
    /// Lista completa da bancada (Explorar → "Ver todos").
    case bancada
}

/// De onde o Explorar abriu um Perfil (`explorar_abriu_perfil`).
public enum OrigemPerfilExplorar: String, Sendable, Hashable, CaseIterable {
    /// Card "Sua bancada em Brasília".
    case bancada
    /// Resultado da busca.
    case busca
    /// Tela "Bancada" (Ver todos).
    case listaCompleta = "lista_completa"
}

/// Catálogo tipado de eventos. Nome e parâmetros são o contrato com o painel de analytics:
/// mudar um nome aqui é mudar o painel. Ids são opacos (strings), sem dado pessoal do usuário.
public enum AnalyticsEvent: Sendable, Hashable {
    case telaVista(AnalyticsScreen)
    case seguiu(pessoaID: String)
    case deixouDeSeguir(pessoaID: String)
    case falhaAoSeguir(pessoaID: String)
    case trocouSegmento(tela: AnalyticsScreen, segmento: String)
    case trocouSecao(tela: AnalyticsScreen, secao: String)
    case abriuExplicacao(postID: String)
    case compartilhouPerfil(pessoaID: String)
    case compartilhouPost(postID: String)
    case abriuAlertas(pessoaID: String)
    case carregouPagina(tela: AnalyticsScreen, pagina: Int)
    case erroDeRede(tela: AnalyticsScreen, codigo: String)
    /// Toque num mês do gráfico da cota (seção Dinheiro). `mes` em `AAAA-MM`.
    case selecionouMesCota(pessoaID: String, mes: String)
    /// Link para fora do app. `destino`: `notas_cota` (lista de notas da cota no site da casa, com `pessoa_id`),
    /// `camara_enquete` e `senado_ecidadania` (aba Participe, sem pessoa: `pessoaID` = `nil`, sem `pessoa_id`).
    case abriuLinkExterno(pessoaID: String?, destino: String)
    /// Busca do Explorar com resposta. **Nunca** o termo (opinião política é dado sensível): só o tamanho dele e
    /// quantos resultados vieram.
    case explorarBusca(tamanhoTermo: Int, resultados: Int)
    /// Escolheu outra UF em "Seu estado" (sigla).
    case explorarMudouUF(uf: String)
    /// Trocou o segmentado Câmara/Senado (`camara` | `senado`).
    case explorarCasa(casa: String)
    case explorarAbriuPerfil(origem: OrigemPerfilExplorar)
    /// Trocou a esfera do segmentado do Entenda (`federal` | `estadual` | `municipal`).
    case entendaEsfera(esfera: String)
    /// Abriu uma página de leitura "Para saber mais" (`id` da leitura).
    case entendaLeitura(id: String)
    /// Tocou no link de um card do Entenda que troca para a aba Explorar.
    case entendaFoiExplorar
    /// Aba Você: ligou ou desligou um aviso (`tipo`: `votos` | `gastos` | `resumo`). Só a escolha fica salva no MVP.
    case voceNotificacao(tipo: String, ligado: Bool)
    case voceModoDados(ligado: Bool)
    /// Escolheu outro tema (`auto` | `claro` | `escuro`).
    case voceTema(tema: String)
    /// Confirmou "Apagar dados deste aparelho".
    case voceApagouDados
    /// Abriu uma página de leitura do "Sobre" (`id` da leitura).
    case voceLeitura(id: String)
    /// Tocou em "N pessoas que você segue" (troca para a aba Início).
    case voceFoiInicio

    /// Nome do evento em snake_case.
    public var name: String {
        switch self {
        case .telaVista: "tela_vista"
        case .seguiu: "seguiu"
        case .deixouDeSeguir: "deixou_de_seguir"
        case .falhaAoSeguir: "falha_ao_seguir"
        case .trocouSegmento: "trocou_segmento"
        case .trocouSecao: "trocou_secao"
        case .abriuExplicacao: "abriu_explicacao"
        case .compartilhouPerfil: "compartilhou_perfil"
        case .compartilhouPost: "compartilhou_post"
        case .abriuAlertas: "abriu_alertas"
        case .carregouPagina: "carregou_pagina"
        case .erroDeRede: "erro_de_rede"
        case .selecionouMesCota: "selecionou_mes_cota"
        case .abriuLinkExterno: "abriu_link_externo"
        case .explorarBusca: "explorar_busca"
        case .explorarMudouUF: "explorar_mudou_uf"
        case .explorarCasa: "explorar_casa"
        case .explorarAbriuPerfil: "explorar_abriu_perfil"
        case .entendaEsfera: "entenda_esfera"
        case .entendaLeitura: "entenda_leitura"
        case .entendaFoiExplorar: "entenda_foi_explorar"
        case .voceNotificacao: "voce_notificacao"
        case .voceModoDados: "voce_modo_dados"
        case .voceTema: "voce_tema"
        case .voceApagouDados: "voce_apagou_dados"
        case .voceLeitura: "voce_leitura"
        case .voceFoiInicio: "voce_foi_inicio"
        }
    }

    /// Parâmetros do evento (sempre string, para qualquer SDK aceitar).
    public var parameters: [String: String] {
        switch self {
        case .telaVista(let tela):
            ["tela": tela.rawValue]
        case .seguiu(let id), .deixouDeSeguir(let id), .falhaAoSeguir(let id),
             .compartilhouPerfil(let id), .abriuAlertas(let id):
            ["pessoa_id": id]
        case .abriuExplicacao(let id), .compartilhouPost(let id):
            ["post_id": id]
        case .trocouSegmento(let tela, let segmento):
            ["tela": tela.rawValue, "segmento": segmento]
        case .trocouSecao(let tela, let secao):
            ["tela": tela.rawValue, "secao": secao]
        case .carregouPagina(let tela, let pagina):
            ["tela": tela.rawValue, "pagina": String(pagina)]
        case .erroDeRede(let tela, let codigo):
            ["tela": tela.rawValue, "codigo": codigo]
        case .selecionouMesCota(let id, let mes):
            ["pessoa_id": id, "mes": mes]
        case .abriuLinkExterno(let id?, let destino):
            ["pessoa_id": id, "destino": destino]
        case .abriuLinkExterno(nil, let destino):
            ["destino": destino]
        case .explorarBusca(let tamanho, let resultados):
            ["tamanho_termo": String(tamanho), "resultados": String(resultados)]
        case .explorarMudouUF(let uf):
            ["uf": uf]
        case .explorarCasa(let casa):
            ["casa": casa]
        case .explorarAbriuPerfil(let origem):
            ["origem": origem.rawValue]
        case .entendaEsfera(let esfera):
            ["esfera": esfera]
        case .entendaLeitura(let id):
            ["id": id]
        case .voceNotificacao(let tipo, let ligado):
            ["tipo": tipo, "ligado": String(ligado)]
        case .voceModoDados(let ligado):
            ["ligado": String(ligado)]
        case .voceTema(let tema):
            ["tema": tema]
        case .voceLeitura(let id):
            ["id": id]
        case .entendaFoiExplorar, .voceApagouDados, .voceFoiInicio:
            [:]
        }
    }
}
