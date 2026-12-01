import Analytics
import Testing
import TestSupport

@Suite("Analytics: catálogo tipado e sinks")
struct AnalyticsTests {
    @Test("A fachada repassa o evento a todos os sinks")
    func repassaATodos() {
        let a = SpyAnalyticsSink()
        let b = SpyAnalyticsSink()
        let analytics = Analytics(sinks: [a, b])

        analytics.track(.seguiu(pessoaID: "cam-1001"))
        analytics.track(.telaVista(.perfil))

        #expect(a.events == [.seguiu(pessoaID: "cam-1001"), .telaVista(.perfil)])
        #expect(b.events == a.events)
    }

    @Test("Nomes e parâmetros estáveis (contrato com o painel)", arguments: [
        (AnalyticsEvent.telaVista(.inicio), "tela_vista", ["tela": "inicio"]),
        (.seguiu(pessoaID: "cam-1001"), "seguiu", ["pessoa_id": "cam-1001"]),
        (.deixouDeSeguir(pessoaID: "x"), "deixou_de_seguir", ["pessoa_id": "x"]),
        (.falhaAoSeguir(pessoaID: "x"), "falha_ao_seguir", ["pessoa_id": "x"]),
        (.trocouSegmento(tela: .perfil, segmento: "numeros"), "trocou_segmento", ["tela": "perfil", "segmento": "numeros"]),
        (.trocouSecao(tela: .perfil, secao: "posts"), "trocou_secao", ["tela": "perfil", "secao": "posts"]),
        (.abriuExplicacao(postID: "p"), "abriu_explicacao", ["post_id": "p"]),
        (.compartilhouPerfil(pessoaID: "x"), "compartilhou_perfil", ["pessoa_id": "x"]),
        (.compartilhouPost(postID: "p"), "compartilhou_post", ["post_id": "p"]),
        (.abriuAlertas(pessoaID: "x"), "abriu_alertas", ["pessoa_id": "x"]),
        (.telaVista(.bancada), "tela_vista", ["tela": "bancada"]),
        (.explorarBusca(tamanhoTermo: 3, resultados: 1), "explorar_busca", ["tamanho_termo": "3", "resultados": "1"]),
        (.explorarMudouUF(uf: "PE"), "explorar_mudou_uf", ["uf": "PE"]),
        (.explorarCasa(casa: "senado"), "explorar_casa", ["casa": "senado"]),
        (.explorarAbriuPerfil(origem: .bancada), "explorar_abriu_perfil", ["origem": "bancada"]),
        (.explorarAbriuPerfil(origem: .busca), "explorar_abriu_perfil", ["origem": "busca"]),
        (.explorarAbriuPerfil(origem: .listaCompleta), "explorar_abriu_perfil", ["origem": "lista_completa"]),
        (.telaVista(.entenda), "tela_vista", ["tela": "entenda"]),
        (.entendaEsfera(esfera: "estadual"), "entenda_esfera", ["esfera": "estadual"]),
        (.entendaLeitura(id: "lei-de-acesso"), "entenda_leitura", ["id": "lei-de-acesso"]),
        (.entendaFoiExplorar, "entenda_foi_explorar", [:]),
        (.carregouPagina(tela: .perfil, pagina: 2), "carregou_pagina", ["tela": "perfil", "pagina": "2"]),
        (.erroDeRede(tela: .inicio, codigo: "503"), "erro_de_rede", ["tela": "inicio", "codigo": "503"]),
        (.selecionouMesCota(pessoaID: "cam-1001", mes: "2027-03"), "selecionou_mes_cota", ["pessoa_id": "cam-1001", "mes": "2027-03"]),
        (.abriuLinkExterno(pessoaID: "cam-1001", destino: "notas_cota"), "abriu_link_externo", ["pessoa_id": "cam-1001", "destino": "notas_cota"]),
        (.abriuLinkExterno(pessoaID: nil, destino: "camara_enquete"), "abriu_link_externo", ["destino": "camara_enquete"]),
        (.abriuLinkExterno(pessoaID: nil, destino: "senado_ecidadania"), "abriu_link_externo", ["destino": "senado_ecidadania"]),
        (.telaVista(.voce), "tela_vista", ["tela": "voce"]),
        (.telaVista(.participe), "tela_vista", ["tela": "participe"]),
        (.voceNotificacao(tipo: "gastos", ligado: false), "voce_notificacao", ["tipo": "gastos", "ligado": "false"]),
        (.voceModoDados(ligado: true), "voce_modo_dados", ["ligado": "true"]),
        (.voceTema(tema: "escuro"), "voce_tema", ["tema": "escuro"]),
        (.voceApagouDados, "voce_apagou_dados", [:]),
        (.voceLeitura(id: "como-usamos-ia"), "voce_leitura", ["id": "como-usamos-ia"]),
        (.voceFoiInicio, "voce_foi_inicio", [:]),
    ])
    func catalogo(evento: AnalyticsEvent, nome: String, parametros: [String: String]) {
        #expect(evento.name == nome)
        #expect(evento.parameters == parametros)
    }

    @Test("Sink de log formata nome e parâmetros em ordem")
    func formatoDoLog() {
        #expect(LogAnalyticsSink.format(.trocouSegmento(tela: .perfil, segmento: "resumo")) == "trocou_segmento {segmento=resumo, tela=perfil}")
        LogAnalyticsSink().track(.telaVista(.perfil))   // não quebra
        Analytics.disabled.track(.telaVista(.perfil))
    }
}
