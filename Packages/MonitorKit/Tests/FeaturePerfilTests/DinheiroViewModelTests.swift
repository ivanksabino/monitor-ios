import Analytics
import DesignSystem
import Domain
@testable import FeaturePerfil
import FeatureFlags
import Foundation
import Routing
import Testing
import TestSupport

/// Monta o `DinheiroViewModel` com dublês.
@MainActor
struct CenarioDinheiro {
    let repo: FakeDinheiroRepository
    let analytics = SpyAnalyticsSink()
    let announcer = SpyAnnouncer()
    let viewModel: DinheiroViewModel

    init(salvo: DinheiroDaPessoa? = nil, rede: Result<DinheiroDaPessoa, AppError> = .success(ExemplosDeDominio.dinheiro())) {
        repo = FakeDinheiroRepository(salvo: salvo, rede: rede)
        viewModel = DinheiroViewModel(pessoaID: "cam-1001", repository: repo, analytics: Analytics(sinks: [analytics]), announcer: announcer)
    }
}

@MainActor
@Suite("DinheiroViewModel")
struct DinheiroViewModelTests {
    private static let outubro = AnoMes(ano: 2027, mes: 10)
    private static let marco = AnoMes(ano: 2027, mes: 3)

    // MARK: - Carregar

    @Test("Sem cache: carregando, depois conteúdo da rede com o último mês selecionado")
    func carregar() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        #expect(vm.state.status == .carregando)
        #expect(vm.state.dinheiro == nil)

        await vm.send(.apareceu)

        #expect(vm.state.status == .conteudo)
        #expect(vm.state.dinheiro == ExemplosDeDominio.dinheiro())
        #expect(!vm.state.doCache)
        #expect(vm.state.erroRevalidacao == nil)
        #expect(!vm.state.mostraAvisoCache)
        #expect(vm.state.mesSelecionado == Self.outubro)
        #expect(await cenario.repo.politicas == [.padrao])
        #expect(cenario.announcer.mensagens.isEmpty)
        #expect(cenario.analytics.events.isEmpty)
    }

    @Test("Cache primeiro (sem anúncio), depois a rede substitui")
    func cacheDepoisRede() async throws {
        let salvo = ExemplosDeDominio.dinheiro(meses: [ExemplosDeDominio.mesCota(1, centavos: 100)])
        let cenario = CenarioDinheiro(salvo: salvo)
        let portao = Portao()
        await cenario.repo.segurarProxima(em: portao)
        let vm = cenario.viewModel

        let carga = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.dinheiro == salvo)
        #expect(vm.state.doCache)
        #expect(!vm.state.mostraAvisoCache)
        #expect(vm.state.mesSelecionado == AnoMes(ano: 2027, mes: 1))

        await portao.abrir()
        await carga.value
        #expect(vm.state.dinheiro == ExemplosDeDominio.dinheiro())
        #expect(!vm.state.doCache)
        // O mês do cache (janeiro) ainda existe na versão nova: fica.
        #expect(vm.state.mesSelecionado == AnoMes(ano: 2027, mes: 1))
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Aparecer de novo (trocar de seção e voltar) não recarrega")
    func apareceuIdempotente() async {
        let cenario = CenarioDinheiro()
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.apareceu)
        #expect(await cenario.repo.politicas == [.padrao])
    }

    // MARK: - Erros

    @Test("Erro de revalidação com cache: sem estado de erro, aviso ligado, sem anúncio")
    func erroComCache() async {
        let salvo = ExemplosDeDominio.dinheiro()
        let cenario = CenarioDinheiro(salvo: salvo, rede: .failure(.semConexao))
        let vm = cenario.viewModel

        await vm.send(.apareceu)

        #expect(vm.state.status == .conteudo)
        #expect(vm.state.dinheiro == salvo)
        #expect(vm.state.doCache)
        #expect(vm.state.erroRevalidacao == .semConexao)
        #expect(vm.state.mostraAvisoCache)
        #expect(cenario.announcer.mensagens.isEmpty)
        #expect(cenario.analytics.events == [.erroDeRede(tela: .perfil, codigo: "sem_conexao")])
    }

    @Test("Erro sem cache + Tentar de novo: anuncia a cada falha; sucesso mostra o conteúdo")
    func erroSemCacheETentarDeNovo() async {
        let cenario = CenarioDinheiro(rede: .failure(.servidorIndisponivel))
        await cenario.repo.responder([.failure(.servidorIndisponivel), .failure(.servidorIndisponivel), .success(ExemplosDeDominio.dinheiro())])
        let vm = cenario.viewModel

        await vm.send(.apareceu)
        #expect(vm.state.status == .erro(.servidorIndisponivel))
        #expect(vm.state.dinheiro == nil)
        #expect(cenario.announcer.mensagens == ["Não foi possível carregar os dados de dinheiro."])

        // Falhou de novo: continua no erro (o botão fica) e anuncia de novo.
        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.status == .erro(.servidorIndisponivel))
        #expect(cenario.announcer.mensagens.count == 2)

        await vm.send(.tocouTentarDeNovo)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.mesSelecionado == Self.outubro)
        #expect(!vm.state.mostraAvisoCache)
        #expect(cenario.announcer.mensagens.count == 2)
        #expect(await cenario.repo.politicas == [.padrao, .padrao, .padrao])
        #expect(cenario.analytics.events.filter { $0.name == "erro_de_rede" }.count == 2)
    }

    @Test("Tela saiu no meio da carga (task cancelada): não mostra erro nem anuncia")
    func cancelado() async throws {
        let cenario = CenarioDinheiro(rede: .failure(.semConexao))
        let portao = Portao()
        await cenario.repo.segurarProxima(em: portao)
        let vm = cenario.viewModel
        let carga = Task { await vm.send(.apareceu) }
        try await portao.aguardarChegadas(1)
        await cenario.repo.responder([.success(ExemplosDeDominio.dinheiro())])
        carga.cancel()
        await portao.abrir()
        await carga.value
        // Responder depois do cancelamento: a próxima aparição carrega de novo.
        await vm.send(.apareceu)
        #expect(vm.state.status == .conteudo)
        #expect(await cenario.repo.politicas.count == 2)
    }

    // MARK: - Vazios

    @Test("Vazio: cota sem meses, nada empenhado e nenhuma declaração")
    func vazio() async {
        let cenario = CenarioDinheiro(rede: .success(ExemplosDeDominio.dinheiroVazio()))
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.status == .vazio)
        #expect(cenario.viewModel.state.mesSelecionado == nil)
    }

    @Test("Bloco vazio (só a cota): continua conteúdo, sem mês selecionado")
    func blocoVazio() async {
        let cenario = CenarioDinheiro(rede: .success(ExemplosDeDominio.dinheiro(meses: [])))
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.status == .conteudo)
        #expect(cenario.viewModel.state.dinheiro?.cota?.vazia == true)
        #expect(cenario.viewModel.state.mesSelecionado == nil)
        // Tocar num mês que não existe não faz nada.
        await cenario.viewModel.send(.tocouMes(Self.marco))
        #expect(cenario.viewModel.state.mesSelecionado == nil)
        #expect(cenario.analytics.events.isEmpty)
    }

    // MARK: - Bloco ausente (D-41)

    @Test("Ausentes e vazios sem nenhum dado = estado Vazio", arguments: [
        ExemplosDeDominio.dinheiro().sem(.cota, .emendas, .patrimonio),
        ExemplosDeDominio.dinheiroVazio().sem(.cota),
        ExemplosDeDominio.dinheiroVazio().sem(.emendas),
        ExemplosDeDominio.dinheiroVazio().sem(.patrimonio),
        ExemplosDeDominio.dinheiroVazio().sem(.emendas, .patrimonio),
    ])
    func ausentesEVazios(dinheiro: DinheiroDaPessoa) async {
        let cenario = CenarioDinheiro(rede: .success(dinheiro))
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.status == .vazio)
        #expect(cenario.viewModel.state.mesSelecionado == nil)
    }

    @Test("Um bloco com dado basta para o estado Conteúdo", arguments: [
        ExemplosDeDominio.dinheiro().sem(.emendas, .patrimonio),
        ExemplosDeDominio.dinheiro().sem(.cota, .patrimonio),
        ExemplosDeDominio.dinheiro().sem(.cota, .emendas),
        ExemplosDeDominio.dinheiro(meses: [], declaracoes: []).sem(.patrimonio),
    ])
    func umBlocoBasta(dinheiro: DinheiroDaPessoa) async {
        let cenario = CenarioDinheiro(rede: .success(dinheiro))
        await cenario.viewModel.send(.apareceu)
        #expect(cenario.viewModel.state.status == .conteudo)
    }

    @Test("Fontes: só as que cobrem bloco presente; bloco vazio conta como presente")
    func fontesDosBlocos() {
        #expect(ExemplosDeDominio.dinheiro().sem(.emendas).fontesDosBlocos.map(\.cobre) == ["cota", "patrimonio"])
        #expect(ExemplosDeDominio.dinheiroVazio().fontesDosBlocos.map(\.cobre) == ["cota", "emendas", "patrimonio"])
        #expect(ExemplosDeDominio.dinheiro().sem(.cota, .emendas, .patrimonio).fontesDosBlocos.isEmpty)
    }

    @Test("Sem cota: tocar mês e Ver notas não fazem nada; a cota que some no refresh limpa o mês")
    func semCota() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        #expect(vm.state.mesSelecionado == Self.outubro)
        await cenario.repo.responder([.success(ExemplosDeDominio.dinheiro().sem(.cota))])
        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.mesSelecionado == nil)

        await vm.send(.tocouMes(Self.marco))
        await vm.send(.tocouVerNotas)
        #expect(vm.state.mesSelecionado == nil)
        #expect(vm.efeitos.isEmpty)
        #expect(cenario.analytics.events.isEmpty)
    }

    @Test("CPF do fornecedor nunca vai para o analytics (D-42)")
    func analyticsSemCPF() async {
        let cpf = "111.222.333-00"
        let comCPF = ExemplosDeDominio.dinheiro(fornecedores: [
            Fornecedor(id: "f1", nome: "Joana Teles Prado", categoria: "Divulgação", notas: 9, valor: Dinheiro(centavos: 100), cpf: cpf),
        ])
        let cenario = CenarioDinheiro(rede: .success(comCPF))
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouMes(Self.marco))
        await vm.send(.tocouVerNotas)
        await cenario.repo.responder([.failure(.semConexao)])
        await vm.send(.puxouParaAtualizar)

        #expect(cenario.analytics.events.map(\.name) == ["selecionou_mes_cota", "abriu_link_externo", "erro_de_rede"])
        for evento in cenario.analytics.events {
            #expect(!String(describing: evento).contains(cpf))
        }
    }

    // MARK: - Mês

    @Test("Tocar num mês troca, registra selecionou_mes_cota e anuncia só o resto do detalhe; de novo, nada")
    func tocarMes() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        await vm.send(.apareceu)

        await vm.send(.tocouMes(Self.marco))
        #expect(vm.state.mesSelecionado == Self.marco)
        #expect(cenario.analytics.events == [.selecionouMesCota(pessoaID: "cam-1001", mes: "2027-03")])
        #expect(cenario.announcer.mensagens == ["Maior item: Divulgação. Maior gasto do ano: impressão de informativo do mandato."])

        // Idempotente: o mesmo mês não muda nada nem anuncia.
        await vm.send(.tocouMes(Self.marco))
        #expect(vm.state.mesSelecionado == Self.marco)
        #expect(cenario.analytics.events.count == 1)
        #expect(cenario.announcer.mensagens.count == 1)

        // Mês fora da lista: nada.
        await vm.send(.tocouMes(AnoMes(ano: 2027, mes: 5)))
        #expect(vm.state.mesSelecionado == Self.marco)
        #expect(cenario.analytics.events.count == 1)
    }

    @Test("Mês sem maior item nem nota: troca sem anúncio")
    func mesSemDetalhe() async {
        let meses = [ExemplosDeDominio.mesCota(1, centavos: 100, maiorItem: nil), ExemplosDeDominio.mesCota(2, centavos: 200)]
        let cenario = CenarioDinheiro(rede: .success(ExemplosDeDominio.dinheiro(meses: meses)))
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.tocouMes(AnoMes(ano: 2027, mes: 1)))
        #expect(cenario.viewModel.state.mesSelecionado == AnoMes(ano: 2027, mes: 1))
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    @Test("Refresh mantém o mês escolhido se ele ainda existe; senão, recai no último")
    func refreshMantemOuRecai() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouMes(Self.marco))

        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.mesSelecionado == Self.marco)

        let semMarco = ExemplosDeDominio.dinheiro(meses: [ExemplosDeDominio.mesCota(1, centavos: 100), ExemplosDeDominio.mesCota(11, centavos: 300)])
        await cenario.repo.responder([.success(semMarco)])
        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.mesSelecionado == AnoMes(ano: 2027, mes: 11))
        #expect(await cenario.repo.politicas == [.padrao, .ignorarCache, .ignorarCache])
    }

    @Test("Refresh que falha com conteúdo na tela: conteúdo da rede fica, sem aviso de cache")
    func refreshFalhaSemAviso() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await cenario.repo.responder([.failure(.semConexao)])
        await vm.send(.puxouParaAtualizar)
        #expect(vm.state.status == .conteudo)
        #expect(vm.state.erroRevalidacao == .semConexao)
        #expect(!vm.state.doCache)
        #expect(!vm.state.mostraAvisoCache)
        #expect(cenario.announcer.mensagens.isEmpty)
    }

    // MARK: - Ver notas

    @Test("Ver notas: efeito de abrir no navegador + abriu_link_externo")
    func verNotas() async {
        let cenario = CenarioDinheiro()
        let vm = cenario.viewModel
        await vm.send(.apareceu)
        await vm.send(.tocouVerNotas)
        #expect(vm.efeitos == [.abrirNoNavegador(URL(string: "https://www.camara.leg.br")!)])
        #expect(cenario.analytics.events == [.abriuLinkExterno(pessoaID: "cam-1001", destino: "notas_cota")])
        #expect(vm.consumirEfeitos().count == 1)
        #expect(vm.efeitos.isEmpty)
    }

    @Test("Sem notas_url, Ver notas não faz nada")
    func verNotasSemURL() async {
        let cenario = CenarioDinheiro(rede: .success(ExemplosDeDominio.dinheiro(notasURL: nil)))
        await cenario.viewModel.send(.apareceu)
        await cenario.viewModel.send(.tocouVerNotas)
        #expect(cenario.viewModel.efeitos.isEmpty)
        #expect(cenario.analytics.events.isEmpty)
    }
}

// MARK: - Dinheiro dentro do Perfil

@MainActor
@Suite("PerfilViewModel + seção Dinheiro")
struct PerfilDinheiroTests {
    private func perfil(
        secaoInicial: PerfilSecao = .posts,
        flags: [FeatureFlag: Bool] = [:],
        criados: Criados
    ) -> (PerfilViewModel, SpyAnalyticsSink, FakePaginator<Post>, FakePessoaRepository) {
        let analytics = SpyAnalyticsSink()
        let lista = FakePaginator<Post>(paginas: Cenario.paginas())
        let pessoas = FakePessoaRepository(rede: .success(Cenario.ana))
        let seguindo = FakeSeguindoRepository()
        let vm = PerfilViewModel(
            pessoaID: Cenario.ana.id,
            obterPerfil: ObterPerfil(repository: pessoas),
            seguir: SeguirPessoa(repository: seguindo),
            seguindoRepository: seguindo,
            posts: lista,
            router: Router(),
            analytics: Analytics(sinks: [analytics]),
            featureFlags: LocalFeatureFlags(overrides: flags),
            announcer: SpyAnnouncer(),
            secaoInicial: secaoInicial,
            makeDinheiro: { id in
                criados.ids.append(id)
                return DinheiroViewModel(pessoaID: id, repository: criados.repo, analytics: Analytics(sinks: [analytics]), announcer: SpyAnnouncer())
            }
        )
        return (vm, analytics, lista, pessoas)
    }

    @MainActor
    final class Criados {
        var ids: [Pessoa.ID] = []
        let repo = FakeDinheiroRepository()
    }

    @Test("Lazy: nada da seção é criado ou pedido até o chip Dinheiro abrir; trocar e voltar mantém o mesmo VM")
    func lazy() async {
        let criados = Criados()
        let (vm, analytics, _, _) = perfil(criados: criados)
        await vm.send(.apareceu)
        #expect(vm.dinheiro == nil)
        #expect(criados.ids.isEmpty)
        #expect(await criados.repo.politicas.isEmpty)
        #expect(await criados.repo.leiturasDoCache == 0)

        await vm.send(.tocouSecao(.dinheiro))
        let filho = vm.dinheiro
        #expect(filho != nil)
        #expect(criados.ids == ["cam-1001"])
        #expect(analytics.events.last == .trocouSecao(tela: .perfil, secao: "dinheiro"))
        await filho?.send(.apareceu)
        await filho?.send(.tocouMes(AnoMes(ano: 2027, mes: 3)))

        await vm.send(.tocouSecao(.posts))
        await vm.send(.tocouSecao(.dinheiro))
        #expect(vm.dinheiro === filho)
        #expect(criados.ids.count == 1)
        await vm.dinheiro?.send(.apareceu)
        #expect(await criados.repo.politicas == [.padrao])
        #expect(vm.dinheiro?.state.mesSelecionado == AnoMes(ano: 2027, mes: 3))
    }

    @Test("Deep link …/dinheiro: abre já na seção, cria o filho no init e não registra trocou_secao")
    func deepLink() async {
        let criados = Criados()
        let (vm, analytics, _, _) = perfil(secaoInicial: .dinheiro, criados: criados)
        #expect(vm.state.secao == .dinheiro)
        #expect(vm.dinheiro != nil)
        await vm.send(.apareceu)
        #expect(!analytics.events.contains { $0.name == "trocou_secao" })
    }

    @Test("Flag mostraDinheiro desligada: o chip continua em Em breve e nada é criado")
    func flagDesligada() async {
        let criados = Criados()
        let (vm, _, _, _) = perfil(flags: [.mostraDinheiro: false], criados: criados)
        #expect(!vm.state.mostraDinheiro)
        await vm.send(.tocouSecao(.dinheiro))
        #expect(vm.state.secao == .dinheiro)
        #expect(vm.dinheiro == nil)
        #expect(criados.ids.isEmpty)
    }

    @Test("Pull-to-refresh com Dinheiro selecionado revalida pessoa e dinheiro, não os posts")
    func refreshNaSecao() async {
        let criados = Criados()
        let (vm, _, lista, pessoas) = perfil(criados: criados)
        await vm.send(.apareceu)
        await vm.send(.tocouSecao(.dinheiro))
        await vm.dinheiro?.send(.apareceu)
        let pedidosAntes = lista.pedidos

        await vm.send(.puxouParaAtualizar)

        #expect(await pessoas.politicas == [.padrao, .ignorarCache])
        #expect(await criados.repo.politicas == [.padrao, .ignorarCache])
        #expect(lista.pedidos == pedidosAntes)
        #expect(!vm.state.atualizando)
    }
}
