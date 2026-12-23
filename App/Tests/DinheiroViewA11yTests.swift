import Domain
import FeaturePerfil
import Foundation
@testable import MonitorCidadao
import Routing
import SwiftUI
import Testing
import UIKit

/// Seção Dinheiro (telas/02-dinheiro.md) renderizada de verdade dentro do Perfil, pelas fixtures, no padrão do
/// `PerfilViewA11yTests` (D-20): lê a árvore `UIAccessibility` (a que o VoiceOver/XCUITest veem) e confere títulos,
/// identificadores, traits, resumo do gráfico, D-22, D-25 e os decorativos fora da árvore.
@MainActor
@Suite("DinheiroView: árvore de acessibilidade", .serialized)
struct DinheiroViewA11yTests {
    struct No: CustomStringConvertible {
        let label: String
        let id: String
        let traits: UIAccessibilityTraits
        let frame: CGRect
        let objeto: NSObject

        var cabecalho: Bool { traits.contains(.header) }
        var description: String { "[\(id)] \(label) \(traits.rawValue)" }
    }

    private static let acessibilidadeLigada: Bool = {
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let ligar = dlsym(lib, "_AXSApplicationAccessibilitySetEnabled") else { return false }
        typealias Ligar = @convention(c) (Bool) -> Void
        unsafeBitCast(ligar, to: Ligar.self)(true)
        return true
    }()

    init() throws {
        try #require(Self.acessibilidadeLigada)
    }

    // MARK: - Apoio

    private func montar(
        _ pessoa: Pessoa.ID = "cam-1001",
        argumentos: [String] = [],
        tamanho: DynamicTypeSize = .large
    ) throws -> UIWindow {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"] + argumentos, database: try .inMemory())
        return try montar(
            AppFactory(container: container).makePerfil(pessoa, secao: .dinheiro, router: Router()), tamanho: tamanho
        )
    }

    /// Só com os blocos pedidos: `presentes` vêm da fixture normal, `vazios` da fixture vazia, o resto fica ausente
    /// (D-41). Combinações que não têm fixture própria.
    private func montarBlocos(presentes: Set<Bloco> = [], vazios: Set<Bloco> = [], emendas: Emendas? = nil) async throws -> UIWindow {
        func ler(_ variante: String) async throws -> DinheiroDaPessoa {
            try await AppContainer(
                launchArguments: ["-fixtures_latencia_ms", "0", "-fixtures_dinheiro", variante], database: try .inMemory()
            ).dinheiroRepository.revalidarDinheiro("cam-1001", politica: .padrao)
        }
        let cheio = try await ler("padrao"), vazio = try await ler("vazio")
        func bloco<B>(_ bloco: Bloco, _ campo: KeyPath<DinheiroDaPessoa, B?>) -> B? {
            presentes.contains(bloco) ? cheio[keyPath: campo] : vazios.contains(bloco) ? vazio[keyPath: campo] : nil
        }
        let dinheiro = DinheiroDaPessoa(
            pessoaID: cheio.pessoaID, ano: cheio.ano, casa: cheio.casa,
            cota: bloco(.cota, \.cota), emendas: emendas ?? bloco(.emendas, \.emendas), patrimonio: bloco(.patrimonio, \.patrimonio),
            fontes: cheio.fontes, atualizadoEm: cheio.atualizadoEm
        )
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory())
        return try montar(PerfilView(viewModel: PerfilViewModel(
            pessoaID: "cam-1001",
            obterPerfil: container.obterPerfil,
            seguir: container.seguirPessoa,
            seguindoRepository: container.seguindoRepository,
            posts: container.makePaginatorPosts("cam-1001"),
            router: Router(),
            analytics: container.analytics,
            featureFlags: container.featureFlags,
            announcer: container.announcer,
            secaoInicial: .dinheiro,
            makeDinheiro: { id in
                DinheiroViewModel(
                    pessoaID: id, repository: DinheiroFixo(dinheiro: dinheiro),
                    analytics: container.analytics, announcer: container.announcer
                )
            }
        )), tamanho: .large)
    }

    private enum Bloco { case cota, emendas, patrimonio }

    private struct DinheiroFixo: DinheiroRepository {
        let dinheiro: DinheiroDaPessoa
        func dinheiroSalvo(_ id: Pessoa.ID) async -> DinheiroDaPessoa? { nil }
        func revalidarDinheiro(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> DinheiroDaPessoa { dinheiro }
        func observarDinheiro(_ id: Pessoa.ID) -> AsyncStream<DinheiroDaPessoa?> { AsyncStream { $0.finish() } }
    }

    private func montar(_ perfil: PerfilView, tamanho: DynamicTypeSize) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Janela alta: a seção inteira cabe sem rolar (a lista do Perfil é preguiçosa).
        window.frame = CGRect(x: 0, y: 0, width: 393, height: tamanho.isAccessibilitySize ? 12_000 : 4_000)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            perfil
        }
        .environment(\.dynamicTypeSize, tamanho))
        window.makeKeyAndVisible()
        return window
    }

    private func arvore(_ window: UIWindow) -> [No] {
        var nos: [No] = []
        var visitados = Set<ObjectIdentifier>()
        func visitar(_ objeto: NSObject) {
            guard visitados.insert(ObjectIdentifier(objeto)).inserted else { return }
            if objeto.isAccessibilityElement {
                nos.append(No(
                    label: objeto.accessibilityLabel ?? "", id: Self.identificador(objeto),
                    traits: objeto.accessibilityTraits, frame: objeto.accessibilityFrame, objeto: objeto
                ))
                return
            }
            if let elementos = objeto.accessibilityElements as? [NSObject] {
                elementos.forEach(visitar)
            } else {
                let total = objeto.accessibilityElementCount()
                if total != NSNotFound, total > 0 {
                    for indice in 0..<total {
                        if let elemento = objeto.accessibilityElement(at: indice) as? NSObject { visitar(elemento) }
                    }
                }
            }
            if let view = objeto as? UIView, !view.isHidden, !view.accessibilityElementsHidden {
                view.subviews.forEach(visitar)
            }
        }
        window.layoutIfNeeded()
        visitar(window)
        return nos
    }

    /// BUG-012: os 10 meses em ordem, seguidos na leitura, e todos filhos do grupo "Escolha um mês".
    private func conferirOrdemDosMeses(_ meses: [No], nos: [No], window: UIWindow) throws {
        let esperados = (1...10).map { String(format: "dinheiro_cota_mes_2027-%02d", $0) }
        #expect(meses.map(\.id) == esperados)
        let indices = meses.compactMap { mes in nos.firstIndex { $0.objeto === mes.objeto } }
        let inicio = indices.first ?? 0
        #expect(indices == Array(inicio..<(inicio + 10)), "meses não contíguos: \(indices)")
        let filhos = Self.filhosDoGrupo("dinheiro_cota_meses", em: window)
        #expect(filhos == esperados, "filhos do grupo: \(filhos)")
    }

    /// Ids dos elementos que o contêiner `id` entrega pelo `accessibilityElements` (o que o VoiceOver percorre).
    private static func filhosDoGrupo(_ id: String, em window: UIWindow) -> [String] {
        var visitados = Set<ObjectIdentifier>()
        func filhos(_ objeto: NSObject) -> [NSObject] {
            if let elementos = objeto.accessibilityElements as? [NSObject] { return elementos }
            let total = objeto.accessibilityElementCount()
            guard total != NSNotFound, total > 0 else { return [] }
            return (0..<total).compactMap { objeto.accessibilityElement(at: $0) as? NSObject }
        }
        func achar(_ objeto: NSObject) -> NSObject? {
            guard visitados.insert(ObjectIdentifier(objeto)).inserted else { return nil }
            if identificador(objeto) == id { return objeto }
            for filho in filhos(objeto) { if let achado = achar(filho) { return achado } }
            if let view = objeto as? UIView { for sub in view.subviews { if let achado = achar(sub) { return achado } } }
            return nil
        }
        guard let grupo = achar(window) else { return [] }
        return filhos(grupo).map(identificador)
    }

    private static func identificador(_ objeto: NSObject) -> String {
        if let id = (objeto as? UIAccessibilityIdentification)?.accessibilityIdentifier, !id.isEmpty { return id }
        let seletor = NSSelectorFromString("accessibilityIdentifier")
        guard objeto.responds(to: seletor) else { return "" }
        return objeto.perform(seletor)?.takeUnretainedValue() as? String ?? ""
    }

    private func esperarArvore(_ window: UIWindow, timeout: Duration = .seconds(15), _ condicao: ([No]) -> Bool) async throws -> [No] {
        let limite = ContinuousClock.now + timeout
        while true {
            let nos = arvore(window)
            if condicao(nos) { return nos }
            guard ContinuousClock.now < limite else {
                Issue.record("árvore não chegou ao estado esperado: \(nos)")
                return nos
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func no(_ id: String, em nos: [No]) -> No? {
        nos.first { $0.id == id }
    }

    private func tem(_ id: String) -> ([No]) -> Bool {
        { nos in nos.contains { $0.id == id } }
    }

    // MARK: - Conteúdo (Ana Ribeiro, cam-1001)

    @Test("Hierarquia: h2 oculto 'Dinheiro' seguido dos h3 dos cards; overline 'Como ler' não é título")
    func hierarquia() async throws {
        let window = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))

        let titulo = try #require(no("dinheiro_titulo", em: nos))
        #expect(titulo.label == "Dinheiro")
        #expect(titulo.cabecalho)
        let titulos = nos.filter(\.cabecalho).map(\.label)
        let esperados = ["Dinheiro", "Cota parlamentar em 2027", "Para onde foi", "Quem mais recebeu", "Emendas", "Patrimônio declarado"]
        let posicoes = esperados.compactMap { titulos.firstIndex(of: $0) }
        #expect(posicoes.count == esperados.count, "títulos: \(titulos)")
        #expect(posicoes == posicoes.sorted(), "ordem dos títulos: \(titulos)")
        #expect(no("dinheiro_cota_titulo", em: nos)?.cabecalho == true)
        let comoLer = try #require(no("dinheiro_como_ler", em: nos))
        #expect(!comoLer.cabecalho)
        #expect(comoLer.label.hasPrefix("Como ler. Cota não é salário."))
        #expect(!titulos.contains { $0.uppercased() == "COMO LER" || $0 == "Como ler" })
    }

    @Test("Gráfico: resumo como imagem, meses no contrato de abas, siglas fora da árvore")
    func grafico() async throws {
        let window = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_cota_mes_2027-10"))

        let resumo = try #require(no("dinheiro_cota_resumo_grafico", em: nos))
        #expect(resumo.traits.contains(.image))
        #expect(resumo.label == "Gasto da cota por mês em 2027, de janeiro a outubro. Maior em março, 14,2 mil reais; menor em janeiro, 6,1 mil reais.")

        let meses = nos.filter { $0.id.hasPrefix("dinheiro_cota_mes_") }
        #expect(meses.count == 10)
        try conferirOrdemDosMeses(meses, nos: nos, window: window)
        let outubro = try #require(no("dinheiro_cota_mes_2027-10", em: nos))
        #expect(outubro.label == "Outubro, 12,7 mil reais")
        #expect(outubro.traits.contains(.button) && outubro.traits.contains(.selected))
        #expect(meses.filter { $0.traits.contains(.selected) }.count == 1)
        // Resumo vem antes das barras na ordem de leitura.
        let indiceResumo = try #require(nos.firstIndex { $0.id == "dinheiro_cota_resumo_grafico" })
        let indicePrimeiroMes = try #require(nos.firstIndex { $0.id == "dinheiro_cota_mes_2027-01" })
        #expect(indiceResumo < indicePrimeiroMes)
        // D-27: a coluna inteira é o alvo (passa no AA 24 × 24).
        #expect(outubro.frame.width >= 24 && outubro.frame.height >= 24, "\(outubro.frame)")
        // Siglas fora da árvore.
        #expect(!nos.contains { ["J", "F", "M", "A", "S", "O"].contains($0.label) })

        let total = try #require(no("dinheiro_cota_total", em: nos))
        #expect(total.label == "112,3 mil reais; média de 11,2 mil reais por mês, de janeiro a outubro")
        let detalhe = try #require(no("dinheiro_cota_detalhe", em: nos))
        #expect(detalhe.label.hasPrefix("Outubro: 12,7 mil reais. Maior item: Passagens aéreas."))
    }

    @Test("Trocar de mês pelo elemento (como o VoiceOver): seleção e detalhe mudam; tocar de novo não muda")
    func trocarMes() async throws {
        let window = try montar()
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("dinheiro_cota_mes_2027-03"))
        let marco = try #require(no("dinheiro_cota_mes_2027-03", em: antes))
        #expect(marco.objeto.accessibilityActivate())

        let depois = try await esperarArvore(window) { nos in
            nos.first { $0.id == "dinheiro_cota_mes_2027-03" }?.traits.contains(.selected) == true
        }
        #expect(no("dinheiro_cota_mes_2027-10", em: depois)?.traits.contains(.selected) == false)
        #expect(no("dinheiro_cota_detalhe", em: depois)?.label
            == "Março: 14,2 mil reais. Maior item: Divulgação. Maior gasto do ano: impressão de informativo do mandato.")
    }

    @Test("Listas: uma parada por linha, destaques D-22, patrimônio, link e decorativos fora")
    func linhas() async throws {
        let window = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))

        #expect(no("dinheiro_categoria_passagens", em: nos)?.label == "Passagens aéreas, 48,1 mil reais, 43% da cota")
        #expect(no("dinheiro_fornecedor_forn-cam-1001-01", em: nos)?.label == "Agência Voa Mais Ltda, passagens, 31 notas, 29,7 mil reais")
        // A mesma UF em duas linhas: cada uma é uma parada, com o id da posição (D-47).
        #expect(nos.filter { $0.id.hasPrefix("dinheiro_emenda_") }.map(\.id) == ["dinheiro_emenda_1", "dinheiro_emenda_2", "dinheiro_emenda_3"])
        #expect(no("dinheiro_emenda_1", em: nos)?.label == "Paraíba, saúde, 2,4 milhões de reais pagos")
        #expect(no("dinheiro_emenda_2", em: nos)?.label == "Paraíba, educação, 200 mil reais pagos")
        #expect(no("dinheiro_emenda_3", em: nos)?.label == "Vários estados, assistência social, 100 mil reais pagos")
        #expect(no("dinheiro_emendas_outros", em: nos)?.label == "Outros 2 destinos, 400 mil reais pagos")
        #expect(no("dinheiro_emendas_empenhadas", em: nos)?.label == "8,4 milhões de reais, empenhados em emendas")
        #expect(no("dinheiro_emendas_pagas", em: nos)?.label == "3,1 milhões de reais, já pagos")
        let progresso = try #require(no("dinheiro_emendas_progresso", em: nos))
        #expect(progresso.traits.contains(.image))
        #expect(progresso.label == "37% do valor empenhado em emendas já foi pago")
        #expect(no("dinheiro_emendas_legenda", em: nos)?.label == "37% pago. O resto depende do governo federal liberar.")
        #expect(no("dinheiro_patrimonio_2026", em: nos)?.label == "1,24 milhão de reais, declarado ao TSE na eleição de 2026")
        #expect(no("dinheiro_patrimonio_2022", em: nos)?.label == "980 mil reais, declarado ao TSE na eleição de 2022")
        #expect(no("dinheiro_patrimonio_nota", em: nos)?.label.hasPrefix("Alta de 27%. Quem declara é a própria candidata") == true)

        let link = try #require(no("dinheiro_ver_notas", em: nos))
        // D-33: texto visível primeiro, aviso no fim (sem dica duplicando o aviso).
        #expect(link.label == "Ver as 214 notas na Câmara. Abre fora do app")
        #expect(link.traits.contains(.link))
        #expect(!link.traits.contains(.button))
        #expect((link.objeto.accessibilityHint ?? "").isEmpty)
        #expect(link.frame.height >= 44, "\(link.frame)")

        let fontes = try #require(no("dinheiro_fontes", em: nos))
        #expect(fontes.label.contains("atualizada em 19 de novembro de 2027"))
        #expect(!fontes.label.contains("·"))

        // Só duas imagens na seção (resumo do gráfico e progresso das emendas): as barras de categoria são decorativas.
        let imagens = nos.filter { $0.id.hasPrefix("dinheiro_") && $0.traits.contains(.image) }.map(\.id)
        #expect(Set(imagens) == ["dinheiro_cota_resumo_grafico", "dinheiro_emendas_progresso"])

        for id in ["dinheiro_titulo", "dinheiro_cota_titulo", "dinheiro_cota_total", "dinheiro_cota_resumo_grafico",
                   "dinheiro_cota_detalhe", "dinheiro_categorias_titulo", "dinheiro_fornecedores_titulo", "dinheiro_ver_notas",
                   "dinheiro_emendas_titulo", "dinheiro_emendas_empenhadas", "dinheiro_emendas_pagas", "dinheiro_emendas_progresso",
                   "dinheiro_emendas_legenda", "dinheiro_emendas_outros", "dinheiro_patrimonio_titulo", "dinheiro_patrimonio_nota",
                   "dinheiro_como_ler", "dinheiro_fontes", "perfil_secao_dinheiro"] {
            #expect(no(id, em: nos) != nil, "faltou \(id)")
        }
        #expect(no("perfil_secao_dinheiro", em: nos)?.traits.contains(.selected) == true)
        #expect(no("dinheiro_aviso_cache", em: nos) == nil)
        #expect(no("dinheiro_emendas_nota", em: nos) == nil)
    }

    // MARK: - Senado e tamanho de acessibilidade

    @Test("Senadora (sen-2001): 1 bloco de patrimônio sem variação, 2 fornecedores, 'no Senado', 'senadores'")
    func senado() async throws {
        let window = try montar("sen-2001")
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))

        #expect(no("dinheiro_cota_total", em: nos)?.label.hasPrefix("154 mil reais") == true)
        #expect(nos.filter { $0.id.hasPrefix("dinheiro_fornecedor_") }.count == 2)
        #expect(no("dinheiro_ver_notas", em: nos)?.label == "Ver as 176 notas no Senado. Abre fora do app")
        #expect(no("dinheiro_patrimonio_2026", em: nos)?.label == "980 mil reais, declarado ao TSE na eleição de 2026")
        #expect(nos.filter { $0.id.hasPrefix("dinheiro_patrimonio_20") }.count == 1)
        let nota = try #require(no("dinheiro_patrimonio_nota", em: nos))
        #expect(!nota.label.contains("Alta") && !nota.label.contains("Baixa"))
        #expect(no("dinheiro_como_ler", em: nos)?.label.contains("senadores") == true)
        #expect(no("dinheiro_emendas_outros", em: nos) == nil)
        // Nota do servidor: uma parada só, a última do card.
        let notas = nos.indices.filter { nos[$0].id == "dinheiro_emendas_nota" }
        #expect(notas.map { nos[$0].label } == ["Inclui 1 emenda reindicada, de autoria original de Carlos Menezes."])
        let indice = try #require(notas.first)
        #expect(nos[indice - 1].id == "dinheiro_emenda_1")
        #expect(nos[indice + 1].id == "dinheiro_patrimonio_titulo")
    }

    @Test("Tamanho de acessibilidade (AX3): gráfico vira lista de meses com a mesma semântica e alvo de 44 pt (D-27)")
    func listaDeMeses() async throws {
        let window = try montar(tamanho: .accessibility3)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_cota_mes_2027-10"))

        let meses = nos.filter { $0.id.hasPrefix("dinheiro_cota_mes_") }
        #expect(meses.count == 10)
        try conferirOrdemDosMeses(meses, nos: nos, window: window)
        let outubro = try #require(no("dinheiro_cota_mes_2027-10", em: nos))
        #expect(outubro.label == "Outubro, 12,7 mil reais")
        #expect(outubro.traits.contains(.button) && outubro.traits.contains(.selected))
        for mes in meses {
            #expect(mes.frame.height >= 44, "\(mes.id) \(mes.frame)")
        }
        #expect(no("dinheiro_cota_resumo_grafico", em: nos)?.traits.contains(.image) == true)
    }

    // MARK: - Estados

    @Test("Vazio (fixtures_dinheiro=vazio): h2 + mensagem + fontes, sem os cards")
    func vazio() async throws {
        let window = try montar(argumentos: ["-fixtures_dinheiro", "vazio"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_vazio"))

        #expect(no("dinheiro_vazio", em: nos)?.label == "Ainda não há dados de dinheiro desta pessoa em 2027.")
        #expect(no("dinheiro_titulo", em: nos)?.cabecalho == true)
        #expect(no("dinheiro_fontes", em: nos) != nil)
        for id in ["dinheiro_cota_titulo", "dinheiro_emendas_titulo", "dinheiro_patrimonio_titulo", "dinheiro_como_ler"] {
            #expect(no(id, em: nos) == nil, "não devia ter \(id)")
        }
    }

    @Test("Parcial (fixtures_dinheiro=parcial, D-41 e D-42): Emendas some inteira; CPF na parada do fornecedor",
          arguments: [DynamicTypeSize.large, .accessibility3])
    func parcial(tamanho: DynamicTypeSize) async throws {
        let window = try montar(argumentos: ["-fixtures_dinheiro", "parcial"], tamanho: tamanho)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))

        #expect(!nos.contains { $0.id.hasPrefix("dinheiro_emenda") })
        for id in ["dinheiro_cota_titulo", "dinheiro_categorias_titulo", "dinheiro_fornecedores_titulo",
                   "dinheiro_patrimonio_titulo", "dinheiro_como_ler"] {
            #expect(no(id, em: nos) != nil, "faltou \(id)")
        }
        #expect(no("dinheiro_fornecedor_forn-cam-1001-02", em: nos)?.label
            == "Joana Teles Prado, CPF 111.222.333-00, divulgação, 9 notas, 18,2 mil reais")
        #expect(nos.filter { $0.label.contains("CPF") }.count == 1)
        #expect(no("dinheiro_fornecedor_forn-cam-1001-01", em: nos)?.label == "Agência Voa Mais Ltda, passagens, 31 notas, 29,7 mil reais")
        #expect(no("dinheiro_fontes", em: nos)?.label
            == "Fontes: Câmara dos Deputados (cota, atualizada em 19 de novembro de 2027) e TSE (patrimônio, a cada eleição)")
    }

    @Test("Só patrimônio: somem Cota, Para onde foi, Quem mais recebeu, Emendas e Como ler")
    func soPatrimonio() async throws {
        let window = try await montarBlocos(presentes: [.patrimonio])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))
        #expect(nos.filter { $0.id.hasPrefix("dinheiro_") && $0.cabecalho }.map(\.label) == ["Dinheiro", "Patrimônio declarado"])
        #expect(!nos.contains { $0.id.hasPrefix("dinheiro_cota") || $0.id.hasPrefix("dinheiro_emenda") || $0.id == "dinheiro_como_ler" })
    }

    @Test("Cota presente e vazia: mantém o texto de vazio e o Como ler")
    func cotaVaziaMantemComoLer() async throws {
        let window = try await montarBlocos(presentes: [.patrimonio], vazios: [.cota])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))
        #expect(no("dinheiro_cota_vazio", em: nos)?.label == "Nenhum gasto da cota registrado em 2027 até agora.")
        #expect(no("dinheiro_como_ler", em: nos) != nil)
        #expect(!nos.contains { $0.id.hasPrefix("dinheiro_emenda") })
    }

    @Test("Emendas com empenhado 0 e nota: texto de vazio seguido da nota")
    func notaComEmpenhadoZero() async throws {
        let zero = Dinheiro(centavos: 0)
        let emendas = Emendas(empenhadas: zero, pagas: zero, pagoPct: 0, porDestino: [], outros: nil, nota: "Nota do servidor.")
        let window = try await montarBlocos(presentes: [.patrimonio], emendas: emendas)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_fontes"))
        #expect(nos.filter { $0.id.hasPrefix("dinheiro_emenda") }.map(\.label)
            == ["Emendas", "Nenhuma emenda empenhada em 2027.", "Nota do servidor."])
    }

    @Test("Os três ausentes: estado Vazio, sem linha de fontes")
    func tudoAusente() async throws {
        let window = try await montarBlocos()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_vazio"))
        #expect(nos.map(\.id).filter { $0.hasPrefix("dinheiro_") } == ["dinheiro_titulo", "dinheiro_vazio"])
    }

    @Test("Erro na primeira carga (fixtures_dinheiro=falha_1) e Tentar de novo traz os dados (cam-1002)")
    func erroETentarDeNovo() async throws {
        let window = try montar("cam-1002", argumentos: ["-fixtures_dinheiro", "falha_1"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("dinheiro_erro_tentar"))

        let erro = try #require(no("dinheiro_erro", em: nos))
        #expect(erro.label == "Não foi possível carregar os dados de dinheiro.")
        #expect(!erro.cabecalho)
        let tentar = try #require(no("dinheiro_erro_tentar", em: nos))
        #expect(tentar.traits.contains(.button))
        #expect(tentar.label == "Tentar de novo")
        #expect(tentar.objeto.accessibilityActivate())

        let depois = try await esperarArvore(window, tem("dinheiro_patrimonio_nota"))
        #expect(no("dinheiro_cota_total", em: depois)?.label.hasPrefix("98,8 mil reais") == true)
        #expect(no("dinheiro_patrimonio_nota", em: depois)?.label.hasPrefix("Baixa de 4%.") == true)
        #expect(no("dinheiro_erro_tentar", em: depois) == nil)
    }
}
