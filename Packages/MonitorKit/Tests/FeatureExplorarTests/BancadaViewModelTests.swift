import Analytics
import Domain
@testable import FeatureExplorar
import Routing
import Testing
import TestSupport

@MainActor
@Suite("BancadaViewModel")
struct BancadaViewModelTests {
    /// 12 deputados em duas páginas (8 + 4), como a fixture `bancada_PB_camara_p1/p2`.
    static let paginas: [[PessoaComPresenca]] = {
        let todos = ExemplosDeDominio.bancada(total: 12, quantos: 12).itens
        return [Array(todos.prefix(8)), Array(todos.suffix(4))]
    }()

    @MainActor
    struct Cenario {
        let lista = FakePaginator(paginas: BancadaViewModelTests.paginas)
        let router = Router()
        let analytics = SpyAnalyticsSink()
        let viewModel: BancadaViewModel

        init() {
            viewModel = BancadaViewModel(uf: "PB", casa: .camara, lista: lista, router: router, analytics: Analytics(sinks: [analytics]))
        }
    }

    @Test("Paginar até o fim: 8, depois 12 e fim; tela_vista(bancada) uma vez")
    func paginarAteOFim() async throws {
        let cenario = Cenario()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.itens.count == 8)
        #expect(vm.state.paginacao == .ocioso)

        // Item longe do fim não pede página.
        await vm.send(.chegouPerto(try #require(vm.state.itens.first?.id)))
        #expect(cenario.lista.pedidos == [0])

        await vm.send(.chegouPerto(try #require(vm.state.itens.last?.id)))
        #expect(vm.state.itens.count == 12)
        #expect(vm.state.paginacao == .fim)
        #expect(Set(vm.state.itens.map(\.id)).count == 12)

        await vm.send(.apareceu)
        #expect(cenario.lista.pedidos == [0, 1])
        #expect(cenario.analytics.events == [.telaVista(.bancada)])
    }

    @Test("Erro de página no rodapé e Tentar de novo repete a mesma página")
    func erroDePaginaERetry() async throws {
        let cenario = Cenario()
        let vm = cenario.viewModel
        cenario.lista.falharUmaVez(pagina: 1, com: .semConexao)
        await vm.send(.apareceu)
        await vm.send(.chegouPerto(try #require(vm.state.itens.last?.id)))
        #expect(vm.state.paginacao == .erro(.semConexao, primeiraPagina: false))
        #expect(vm.state.itens.count == 8)

        await vm.send(.tocouTentarDeNovo)
        #expect(cenario.lista.pedidos == [0, 1, 1])
        #expect(vm.state.itens.count == 12)
        #expect(vm.state.paginacao == .fim)
    }

    @Test("Erro da primeira página e Tentar de novo")
    func erroPrimeiraPagina() async {
        let cenario = Cenario()
        cenario.lista.falharUmaVez(pagina: 0, com: .servidorIndisponivel)
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.paginacao == .erro(.servidorIndisponivel, primeiraPagina: true))
        #expect(cenario.viewModel.state.itens.isEmpty)
        await cenario.viewModel.send(.tocouTentarDeNovo)
        #expect(cenario.viewModel.state.itens.count == 8)
    }

    @Test("Linha abre o Perfil com origem lista_completa")
    func abrirPerfil() async {
        let cenario = Cenario()
        await cenario.viewModel.send(.tocouPessoa("cam-1001"))
        #expect(cenario.router.path == [.perfil("cam-1001")])
        #expect(cenario.analytics.events == [.explorarAbriuPerfil(origem: .listaCompleta)])
    }

    @Test("Puxar para atualizar recomeça da primeira página")
    func refresh() async throws {
        let cenario = Cenario()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.chegouPerto(try #require(cenario.viewModel.state.itens.last?.id)))
        await cenario.viewModel.send(.puxouParaAtualizar)
        #expect(cenario.lista.pedidos == [0, 1, 0])
        #expect(cenario.viewModel.state.itens.count == 8)
    }

    @Test("Rodapé: ocioso, carregando, erro e fim")
    func rodape() {
        #expect(BancadaView.rodape(.ocioso) == .ocioso)
        #expect(BancadaView.rodape(.carregandoMais) == .carregando)
        #expect(BancadaView.rodape(.erro(.semConexao, primeiraPagina: false)) == .erro)
        #expect(BancadaView.rodape(.fim) == .fim)
    }
}
