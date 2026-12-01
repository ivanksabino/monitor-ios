import Domain
import Foundation
import Routing
import Testing

@MainActor
@Suite("Router por aba")
struct RouterTests {
    @Test("push, pop e popToRoot mexem só na pilha da aba")
    func pilha() {
        let router = Router()
        router.push(.perfil("cam-1001"))
        router.push(.post("post-1"))
        #expect(router.path == [.perfil("cam-1001"), .post("post-1")])

        router.pop()
        #expect(router.path == [.perfil("cam-1001")])

        router.popToRoot()
        #expect(router.path.isEmpty)
        router.pop()                       // pop na raiz não quebra
        #expect(router.path.isEmpty)
    }

    @Test("push ignora a mesma rota já no topo (toque duplo, D-10)")
    func pushSemRepetir() {
        let router = Router()
        router.push(.perfil("cam-1001"))
        router.push(.perfil("cam-1001"))
        #expect(router.path == [.perfil("cam-1001")])
        router.push(.post("post-1"))
        router.push(.perfil("cam-1001"))   // igual a uma rota mais abaixo, mas não ao topo: empilha
        #expect(router.path == [.perfil("cam-1001"), .post("post-1"), .perfil("cam-1001")])
    }

    @Test("push compara a rota inteira: o mesmo Perfil em outra seção empilha")
    func pushComSecao() {
        let router = Router()
        router.push(.perfil("cam-1001"))
        router.push(.perfil("cam-1001", secao: .posts))
        #expect(router.path == [.perfil("cam-1001")])
        router.push(.perfil("cam-1001", secao: .dinheiro))
        #expect(router.path == [.perfil("cam-1001"), .perfil("cam-1001", secao: .dinheiro)])
    }

    @Test("reset troca a pilha inteira (deep link)")
    func reset() {
        let router = Router(path: [.perfil("cam-1001"), .post("post-1")])
        router.reset([.perfil("sen-2001")])
        #expect(router.path == [.perfil("sen-2001")])
    }

    @Test("Sheet apresenta e fecha")
    func sheet() {
        let router = Router()
        router.present(.alertas("cam-1001"))
        #expect(router.sheet == .alertas("cam-1001"))
        #expect(router.sheet?.id == "alertas/cam-1001")
        router.dismissSheet()
        #expect(router.sheet == nil)
    }

    @Test("Routers de abas diferentes são independentes")
    func independentes() {
        let inicio = Router()
        let explorar = Router()
        inicio.push(.perfil("cam-1001"))
        #expect(explorar.path.isEmpty)
    }
}

@Suite("Deep link")
struct DeepLinkTests {
    @Test("monitorcidadao://perfil/{id} abre o Perfil na aba Início")
    func perfil() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://perfil/cam-1001")!))
        #expect(link.tab == .inicio)
        #expect(link.stack == [.perfil(Pessoa.ID("cam-1001"))])
    }

    @Test("monitorcidadao://perfil/{id}/dinheiro abre o Perfil já na seção Dinheiro")
    func perfilDinheiro() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://perfil/sen-2001/dinheiro")!))
        #expect(link.tab == .inicio)
        #expect(link.stack == [.perfil("sen-2001", secao: .dinheiro)])
        #expect(link.stack != [.perfil("sen-2001")])   // a rota inteira conta (dedupe D-10)
    }

    @Test("Seção desconhecida no deep link abre o Perfil em Posts")
    func perfilSecaoDesconhecida() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://perfil/cam-1001/xyz")!))
        #expect(link.stack == [.perfil("cam-1001", secao: .posts)])
        #expect(link.stack == [.perfil("cam-1001")])
    }

    @Test("monitorcidadao://post/{id} abre o Post")
    func post() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://post/post-cam-1001-02")!))
        #expect(link.stack == [.post("post-cam-1001-02")])
    }

    @Test("Links inválidos são ignorados", arguments: [
        "https://perfil/cam-1001", "monitorcidadao://perfil", "monitorcidadao://perfil/a/b/c", "monitorcidadao://post/a/b",
        "monitorcidadao://desconhecido/1", "monitorcidadao:///cam-1001",
    ])
    func invalidos(url: String) {
        #expect(DeepLink(url: URL(string: url)!) == nil)
    }

    @Test("Identificadores de teste das abas")
    func testIDs() {
        #expect(Tab.allCases.map(\.testID) == ["tab_inicio", "tab_explorar", "tab_entenda", "tab_participe", "tab_voce"])
    }
}

@MainActor
@Suite("Navegação da casca (abas + deep link)")
struct AppNavigationTests {
    @Test("Um Router por aba; começa na aba Início")
    func routersPorAba() {
        let navigation = AppNavigation()
        #expect(navigation.selectedTab == .inicio)
        #expect(Set(navigation.routers.keys) == Set(Tab.allCases))
        #expect(navigation.router(for: .inicio) !== navigation.router(for: .explorar))
    }

    @Test("Deep link de perfil abre o Perfil na aba Início, sem mexer nas outras abas")
    func deepLinkPerfil() throws {
        let navigation = AppNavigation(selectedTab: .entenda)
        navigation.router(for: .entenda).push(.tema("t-1"))
        navigation.router(for: .inicio).push(.perfil("cam-1002"))
        navigation.router(for: .inicio).present(.alertas("cam-1002"))

        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/cam-1001"))))
        #expect(navigation.selectedTab == .inicio)
        #expect(navigation.router(for: .inicio).path == [.perfil("cam-1001")])
        #expect(navigation.router(for: .inicio).sheet == nil)
        #expect(navigation.router(for: .entenda).path == [.tema("t-1")])
    }

    @Test("URL que não é do app não muda nada")
    func urlInvalida() throws {
        let navigation = AppNavigation(selectedTab: .voce)
        #expect(!navigation.open(url: try #require(URL(string: "https://monitorcidadao.invalid/perfil/cam-1001"))))
        #expect(!navigation.open(url: try #require(URL(string: "monitorcidadao://perfil"))))
        #expect(navigation.selectedTab == .voce)
        #expect(navigation.router(for: .inicio).path.isEmpty)
    }

    @Test("Trocar de aba não mexe na pilha de nenhuma aba")
    func trocarDeAba() {
        let navigation = AppNavigation()
        navigation.router(for: .inicio).push(.perfil("cam-1001"))
        navigation.select(.explorar)
        #expect(navigation.selectedTab == .explorar)
        #expect(navigation.router(for: .inicio).path == [.perfil("cam-1001")])

        navigation.select(.inicio)
        #expect(navigation.selectedTab == .inicio)
        #expect(navigation.router(for: .inicio).path == [.perfil("cam-1001")])
    }

    @Test("Tocar na aba já selecionada volta à raiz dela, sem mexer nas outras (D-10)")
    func tocarNaAbaSelecionada() {
        let navigation = AppNavigation()
        navigation.router(for: .inicio).push(.perfil("cam-1001"))
        navigation.router(for: .inicio).push(.post("post-1"))
        navigation.router(for: .explorar).push(.tema("t-1"))

        navigation.select(.inicio)
        #expect(navigation.selectedTab == .inicio)
        #expect(navigation.router(for: .inicio).path.isEmpty)
        #expect(navigation.router(for: .explorar).path == [.tema("t-1")])

        navigation.select(.inicio)   // já na raiz: nada muda
        #expect(navigation.router(for: .inicio).path.isEmpty)
    }
}

@Suite("Deep links do Explorar")
struct DeepLinkExplorarTests {
    @Test("monitorcidadao://explorar seleciona a aba, na raiz")
    func aba() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://explorar")!))
        #expect(link.tab == .explorar)
        #expect(link.stack.isEmpty)
    }

    @Test("monitorcidadao://explorar/bancada/{uf}/{casa} empilha a Bancada", arguments: [
        ("monitorcidadao://explorar/bancada/PB/camara", "PB", Casa.camara),
        ("monitorcidadao://explorar/bancada/PE/senado", "PE", Casa.senado),
        ("monitorcidadao://explorar/bancada/pb/Senado", "PB", Casa.senado),
    ])
    func bancada(url: String, uf: String, casa: Casa) throws {
        let link = try #require(DeepLink(url: URL(string: url)!))
        #expect(link.tab == .explorar)
        #expect(link.stack == [.bancada(uf: uf, casa: casa)])
    }

    @Test("UF ou casa inválida (ou outro caminho) só seleciona a aba", arguments: [
        "monitorcidadao://explorar/bancada/XX/camara",
        "monitorcidadao://explorar/bancada/PB/assembleia",
        "monitorcidadao://explorar/bancada/PB",
        "monitorcidadao://explorar/qualquer",
    ])
    func invalida(url: String) throws {
        let link = try #require(DeepLink(url: URL(string: url)!))
        #expect(link.tab == .explorar)
        #expect(link.stack.isEmpty)
    }

    @Test("Deep link troca a pilha da aba Explorar e fecha a sheet dela")
    @MainActor
    func aplica() throws {
        let navigation = AppNavigation()
        let explorar = navigation.router(for: .explorar)
        explorar.push(.emBreve(titulo: "Saúde"))
        #expect(navigation.open(url: URL(string: "monitorcidadao://explorar/bancada/PE/camara")!))
        #expect(navigation.selectedTab == .explorar)
        #expect(explorar.path == [.bancada(uf: "PE", casa: .camara)])
        #expect(navigation.router(for: .inicio).path.isEmpty)
        #expect(navigation.open(url: URL(string: "monitorcidadao://explorar")!))
        #expect(explorar.path.isEmpty)
    }

    @Test("UnidadeFederativa: 27 siglas na ordem dos nomes; sigla em maiúsculas")
    func unidadesFederativas() {
        #expect(UnidadeFederativa.siglas.count == 27)
        #expect(Set(UnidadeFederativa.siglas).count == 27)
        #expect(UnidadeFederativa.siglas.first == "AC")
        #expect(UnidadeFederativa.siglas.last == "TO")
        #expect(UnidadeFederativa.sigla("pe") == "PE")
        #expect(UnidadeFederativa.sigla("XX") == nil)
    }
}

@Suite("Deep links do Entenda")
struct DeepLinkEntendaTests {
    @Test("monitorcidadao://entenda seleciona a aba, na raiz, sem mudar a esfera")
    func aba() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://entenda")!))
        #expect(link.tab == .entenda)
        #expect(link.stack.isEmpty)
        #expect(link.esfera == nil)
    }

    @Test("monitorcidadao://entenda/{esfera} seleciona a aba com a esfera", arguments: [
        ("monitorcidadao://entenda/federal", Esfera.federal),
        ("monitorcidadao://entenda/estadual", Esfera.estadual),
        ("monitorcidadao://entenda/Municipal", Esfera.municipal),
    ])
    func esfera(url: String, esfera: Esfera) throws {
        let link = try #require(DeepLink(url: URL(string: url)!))
        #expect(link.tab == .entenda)
        #expect(link.stack.isEmpty)
        #expect(link.esfera == esfera)
    }

    @Test("monitorcidadao://entenda/leitura/{id} empilha a leitura")
    func leitura() throws {
        let link = try #require(DeepLink(url: URL(string: "monitorcidadao://entenda/leitura/lei-de-acesso")!))
        #expect(link.tab == .entenda)
        #expect(link.stack == [.leitura(id: "lei-de-acesso")])
        #expect(link.esfera == nil)
    }

    @Test("Esfera desconhecida ou outro caminho só seleciona a aba", arguments: [
        "monitorcidadao://entenda/distrital",
        "monitorcidadao://entenda/leitura",
        "monitorcidadao://entenda/federal/executivo",
    ])
    func invalido(url: String) throws {
        let link = try #require(DeepLink(url: URL(string: url)!))
        #expect(link.tab == .entenda)
        #expect(link.stack.isEmpty)
        #expect(link.esfera == nil)
    }

    @Test("Deep link de esfera deixa o pedido na AppNavigation até a aba consumir (uma vez)")
    @MainActor
    func pedidoDeEsfera() throws {
        let navigation = AppNavigation()
        let entenda = navigation.router(for: .entenda)
        entenda.push(.leitura(id: "quem-resolve"))
        #expect(navigation.open(url: URL(string: "monitorcidadao://entenda/estadual")!))
        #expect(navigation.selectedTab == .entenda)
        #expect(entenda.path.isEmpty)
        #expect(navigation.esferaPedida == .estadual)
        #expect(navigation.consumirEsferaPedida() == .estadual)
        #expect(navigation.esferaPedida == nil)
        #expect(navigation.consumirEsferaPedida() == nil)
        // Link sem esfera não cria pedido.
        #expect(navigation.open(url: URL(string: "monitorcidadao://entenda/leitura/lei-de-acesso")!))
        #expect(navigation.esferaPedida == nil)
        #expect(entenda.path == [.leitura(id: "lei-de-acesso")])
    }
}

@Suite("Deep links de Você e Participe")
struct DeepLinkVoceParticipeTests {
    @Test("monitorcidadao://voce e monitorcidadao://participe selecionam a aba, na raiz", arguments: [
        ("monitorcidadao://voce", Tab.voce),
        ("monitorcidadao://VOCE", Tab.voce),
        ("monitorcidadao://participe", Tab.participe),
        ("monitorcidadao://participe/consulta/1", Tab.participe),
    ])
    func aba(url: String, tab: Tab) throws {
        let link = try #require(DeepLink(url: URL(string: url)!))
        #expect(link.tab == tab)
        #expect(link.stack.isEmpty)
    }

    @Test("Aplicar o link de Você seleciona a aba e volta a pilha dela à raiz, sem mexer nas outras")
    @MainActor
    func aplicar() throws {
        let navigation = AppNavigation()
        navigation.router(for: .voce).push(.leitura(id: "como-usamos-ia"))
        navigation.router(for: .inicio).push(.perfil("cam-1001"))
        #expect(navigation.open(url: URL(string: "monitorcidadao://voce")!))
        #expect(navigation.selectedTab == .voce)
        #expect(navigation.router(for: .voce).path.isEmpty)
        #expect(navigation.router(for: .inicio).path == [.perfil("cam-1001")])
        #expect(navigation.open(url: URL(string: "monitorcidadao://participe")!))
        #expect(navigation.selectedTab == .participe)
    }
}
