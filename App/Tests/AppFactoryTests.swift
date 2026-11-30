import APIClient
import Domain
import Foundation
@testable import MonitorCidadao
import Routing
import Storage
import Testing

@MainActor
@Suite("AppFactory e deep link")
struct AppFactoryTests {
    private func makeFactory() throws -> AppFactory {
        AppFactory(container: AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory()))
    }

    @Test("Deep link monitorcidadao://perfil/{id}: aba Início, Perfil empilhado e a factory monta o Perfil dessa pessoa")
    func deepLinkPerfil() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        navigation.select(.explorar)

        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/cam-1002"))))

        #expect(navigation.selectedTab == .inicio)
        let router = navigation.router(for: .inicio)
        #expect(router.path == [.perfil("cam-1002")])
        guard case .perfil(let tela) = factory.make(try #require(router.path.last), router: router) else {
            Issue.record("a rota de perfil deveria montar o Perfil")
            return
        }
        #expect(tela.pessoaID == "cam-1002")
    }

    @Test("Deep link monitorcidadao://perfil/{id}/dinheiro: Perfil na aba Início já na seção Dinheiro")
    func deepLinkDinheiro() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        navigation.select(.voce)

        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/sen-2001/dinheiro"))))

        #expect(navigation.selectedTab == .inicio)
        let router = navigation.router(for: .inicio)
        #expect(router.path == [.perfil("sen-2001", secao: .dinheiro)])
        guard case .perfil(let tela) = factory.make(try #require(router.path.last), router: router) else {
            Issue.record("a rota de perfil deveria montar o Perfil")
            return
        }
        #expect(tela.pessoaID == "sen-2001")
        #expect(tela.secaoInicial == .dinheiro)
    }

    @Test("Seção desconhecida no deep link abre o Perfil em Posts")
    func deepLinkSecaoDesconhecida() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/cam-1001/xyz")))
        let router = navigation.router(for: .inicio)
        guard case .perfil(let tela) = factory.make(try #require(router.path.last), router: router) else {
            Issue.record("a rota de perfil deveria montar o Perfil")
            return
        }
        #expect(tela.secaoInicial == .posts)
    }

    @Test("Chave de Debug -fixtures_dinheiro chega ao resolver das fixtures")
    func chaveFixturesDinheiro() throws {
        let configuracao = try #require(AppContainer.fixtureConfiguration(
            environment: .padrao, launchArguments: ["App", "-fixtures_dinheiro", "falha_1"], bundle: .main
        ))
        let resolver = try #require(configuracao.resolver as? APIFixtureResolver)
        #expect(resolver.dinheiro == .falha1)
        let padrao = try #require(AppContainer.fixtureConfiguration(environment: .padrao, launchArguments: ["App"], bundle: .main))
        #expect((padrao.resolver as? APIFixtureResolver)?.dinheiro == .padrao)
    }

    @Test("Deep link troca a pilha da aba Início e fecha a sheet aberta nela")
    func deepLinkSubstituiPilha() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        let inicio = navigation.router(for: .inicio)
        inicio.push(.perfil("cam-1001"))
        inicio.push(.post("post-9001"))
        inicio.present(.alertas("cam-1001"))

        navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/sen-2001")))

        #expect(inicio.path == [.perfil("sen-2001")])
        #expect(inicio.sheet == nil)
        #expect(navigation.router(for: .explorar).path.isEmpty)
    }

    @Test("BUG-002 r1: deep link de Perfil sobre Perfil na mesma profundidade troca a rota (identidade) e monta a nova pessoa")
    func deepLinkPerfilSobrePerfil() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        let inicio = navigation.router(for: .inicio)
        inicio.push(.perfil("cam-1001"))
        let anterior = try #require(inicio.path.last)

        navigation.open(url: try #require(URL(string: "monitorcidadao://perfil/sen-2001")))

        // Mesma profundidade, rota diferente: é a rota que vira `.id(_:)` do destino na `AbaView`,
        // então o SwiftUI descarta a tela (e o @State do ViewModel) da Ana em vez de reaproveitar.
        let atual = try #require(inicio.path.last)
        #expect(inicio.path.count == 1)
        #expect(atual != anterior)
        guard case .perfil(let tela) = factory.make(atual, router: inicio) else {
            Issue.record("a rota de perfil deveria montar o Perfil")
            return
        }
        #expect(tela.pessoaID == "sen-2001")
    }

    @Test("URL de fora do app não muda a navegação")
    func urlDeFora() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        #expect(!navigation.open(url: try #require(URL(string: "https://exemplo.invalid/perfil/cam-1001"))))
        #expect(navigation.router(for: .inicio).path.isEmpty)
    }

    @Test("Deep link monitorcidadao://explorar/bancada/PE/senado: aba Explorar e a factory monta a Bancada")
    func deepLinkBancada() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://explorar/bancada/PE/senado"))))
        #expect(navigation.selectedTab == .explorar)
        let router = navigation.router(for: .explorar)
        #expect(router.path == [.bancada(uf: "PE", casa: .senado)])
        guard case .bancada(let tela) = factory.make(try #require(router.path.last), router: router) else {
            Issue.record("a rota da bancada deveria montar a tela Bancada")
            return
        }
        #expect(tela.uf == "PE")
        #expect(tela.casa == .senado)
        #expect(navigation.router(for: .inicio).path.isEmpty)
    }

    @Test("Rota emBreve monta a tela Em breve com o título; a raiz do Explorar é a tela real")
    func rotasDoExplorar() throws {
        let factory = try makeFactory()
        let router = Router()
        guard case .emBreve(let tela) = factory.make(.emBreve(titulo: "Saúde"), router: router) else {
            Issue.record("a rota emBreve deveria montar a tela Em breve")
            return
        }
        #expect(tela.titulo == "Saúde")
        guard case .explorar = factory.makeRaiz(.explorar, router: router) else {
            Issue.record("a raiz da aba Explorar deveria ser o Explorar")
            return
        }
    }

    @Test("Deep link monitorcidadao://entenda/leitura/{id}: aba Entenda e a factory monta a leitura")
    func deepLinkLeitura() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://entenda/leitura/quem-resolve"))))
        #expect(navigation.selectedTab == .entenda)
        let router = navigation.router(for: .entenda)
        #expect(router.path == [.leitura(id: "quem-resolve")])
        guard case .leitura(let tela) = factory.make(try #require(router.path.last), router: router) else {
            Issue.record("a rota da leitura deveria montar a página de leitura")
            return
        }
        #expect(tela.id == "quem-resolve")
        #expect(navigation.router(for: .inicio).path.isEmpty)
    }

    @Test("Deep link monitorcidadao://entenda/{esfera}: aba Entenda na raiz e o pedido de esfera na navegação")
    func deepLinkEsfera() throws {
        let factory = try makeFactory()
        let navigation = factory.container.navigation
        navigation.router(for: .entenda).push(.leitura(id: "lei-de-acesso"))
        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://entenda/municipal"))))
        #expect(navigation.selectedTab == .entenda)
        #expect(navigation.router(for: .entenda).path.isEmpty)
        #expect(navigation.esferaPedida == .municipal)
        #expect(navigation.open(url: try #require(URL(string: "monitorcidadao://entenda"))))
        #expect(navigation.selectedTab == .entenda)
    }

    @Test("UF do Explorar nas Preferences (explorar_uf): PB na primeira vez, depois a salva")
    func preferenciaDeUF() {
        let preferencia = UFNasPreferencias(preferences: InMemoryPreferences())
        #expect(preferencia.ufSalva() == "PB")
        preferencia.salvar("PE")
        #expect(preferencia.ufSalva() == "PE")
        #expect(UFNasPreferencias.chave.name == "explorar_uf")
    }

    @Test("Cada rota vira a tela certa")
    func rotas() throws {
        let factory = try makeFactory()
        let router = Router()
        guard case .post(let post) = factory.make(.post("post-9001"), router: router) else {
            Issue.record("rota de post deveria montar o Post")
            return
        }
        #expect(post.postID == "post-9001")
        guard case .emConstrucao = factory.make(.veiculos, router: router) else {
            Issue.record("rota sem tela deveria cair no Em breve")
            return
        }
    }

    @Test("Cada sheet vira a tela certa e o botão de fechar devolve ao Router")
    func sheets() throws {
        let factory = try makeFactory()
        let router = Router()
        guard case .alertas(let alertas) = factory.make(Sheet.alertas("cam-1001"), router: router) else {
            Issue.record("sheet de alertas deveria montar Alertas")
            return
        }
        #expect(alertas.pessoaID == "cam-1001")
        guard case .compartilharPerfil(let compartilhar) = factory.make(Sheet.compartilharPerfil("cam-1001"), router: router) else {
            Issue.record("sheet de compartilhar deveria montar Compartilhar perfil")
            return
        }
        #expect(compartilhar.pessoaID == "cam-1001")
    }

    @Test("Cada aba tem a sua raiz")
    func raizes() throws {
        let factory = try makeFactory()
        let router = Router()
        let esperado: [Routing.Tab: String] = [
            .inicio: "inicio", .explorar: "explorar", .entenda: "entenda", .participe: "participe", .voce: "voce",
        ]
        for tab in Routing.Tab.allCases {
            let raiz = factory.makeRaiz(tab, router: router)
            let nome = switch raiz {
            case .inicio: "inicio"
            case .explorar: "explorar"
            case .entenda: "entenda"
            case .participe: "participe"
            case .voce: "voce"
            }
            #expect(nome == esperado[tab])
        }
    }

    @Test("Rótulos das abas em pt-BR e identificadores tab_<nome>")
    func abas() {
        #expect(Routing.Tab.allCases.map(\.titulo) == ["Início", "Explorar", "Entenda", "Participe", "Você"])
        #expect(Routing.Tab.allCases.map(\.testID) == ["tab_inicio", "tab_explorar", "tab_entenda", "tab_participe", "tab_voce"])
    }

    @Test("Reversão vinda da fila de reenvio vira anúncio com o nome")
    func mensagemDeReversao() {
        let ana = PessoaResumo(id: "cam-1001", nome: "Ana Ribeiro", cargo: .deputadaFederal, partido: "PEX", uf: "PB", iniciais: "AR")
        #expect(AppContainer.mensagem(ReversaoSeguir(pessoa: ana, seguindo: false, erro: .servidorIndisponivel))
            == "Não foi possível seguir Ana Ribeiro. Tente de novo.")
        #expect(AppContainer.mensagem(ReversaoSeguir(pessoa: ana, seguindo: true, erro: .servidorIndisponivel))
            == "Não foi possível deixar de seguir Ana Ribeiro. Tente de novo.")
    }
}
