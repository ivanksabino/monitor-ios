import Database
import Domain
import FeatureEntenda
import Foundation
@testable import MonitorCidadao
import Routing
import Storage
import SwiftUI
import Testing
import UIKit

/// Aba Entenda (telas/04-entenda.md) renderizada de verdade, pelas fixtures, no padrão do `DinheiroViewA11yTests`:
/// lê a árvore `UIAccessibility` (a que o VoiceOver/XCUITest veem) e confere h1/h2 por card (overline + nome num
/// cabeçalho só), cada bloco "Faz: …" como um elemento, o segmentado no contrato de abas, o mito, as linhas
/// "Para saber mais" como um botão cada, decorativos fora da árvore, AX5 sem corte, tema escuro e a leitura.
@MainActor
@Suite("EntendaView: árvore de acessibilidade", .serialized)
struct EntendaViewA11yTests {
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
        tamanho: DynamicTypeSize = .large,
        esquema: ColorScheme = .light,
        argumentos: [String] = [],
        preferences: InMemoryPreferences = InMemoryPreferences(),
        tela: (AppFactory, Router) -> AnyView = { factory, router in AnyView(factory.makeEntenda(router: router)) }
    ) throws -> (UIWindow, AppContainer) {
        let container = AppContainer(
            launchArguments: ["-fixtures_latencia_ms", "0"] + argumentos,
            database: try .inMemory(),
            preferences: preferences
        )
        let factory = AppFactory(container: container)
        let router = container.navigation.router(for: .entenda)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Janela alta: a tela inteira cabe sem rolar.
        window.frame = CGRect(x: 0, y: 0, width: 393, height: tamanho.isAccessibilitySize ? 20_000 : 5_000)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            tela(factory, router)
        }
        .environment(\.dynamicTypeSize, tamanho)
        .environment(\.colorScheme, esquema))
        window.makeKeyAndVisible()
        return (window, container)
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

    private func aguardarCondicao(timeout: Duration = .seconds(5), _ condicao: () -> Bool) async throws {
        let limite = ContinuousClock.now + timeout
        while !condicao() {
            guard ContinuousClock.now < limite else {
                Issue.record("condição não ficou verdadeira")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: - Federal (padrão)

    @Test("Hierarquia: h1 Entenda → h2 por card (overline + nome) → h2 do mito → h2 Para saber mais; overline nunca solto")
    func hierarquia() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_leitura_quem-resolve"))

        let titulo = try #require(no("entenda_titulo", em: nos))
        #expect(titulo.label == "Entenda")
        #expect(titulo.cabecalho)
        let titulos = nos.filter(\.cabecalho).map(\.label)
        #expect(titulos == [
            "Entenda",
            "Executivo: Presidência da República",
            "Legislativo: Congresso Nacional",
            "Judiciário: STF, STJ e Justiça Federal",
            "Mito ou verdade? Deputado federal traz dinheiro para a cidade?",
            "Para saber mais",
        ], "títulos: \(titulos)")
        #expect(no("entenda_poder_executivo", em: nos)?.cabecalho == true)
        // Overline, nome, letra e rótulos em caixa alta não aparecem soltos.
        let soltos = ["EXECUTIVO", "Executivo", "Presidência da República", "E", "L", "J", "FAZ", "NÃO FAZ", "MITO OU VERDADE?"]
        #expect(!nos.contains { soltos.contains($0.label) }, "\(nos.filter { soltos.contains($0.label) })")
        #expect(no("entenda_subtitulo", em: nos)?.label == "O que cada poder faz, o que ele te deve e como cobrar.")
    }

    @Test("Cada bloco é um elemento 'Rótulo: texto', na ordem Faz → Não faz → Tem o dever de → Você pode")
    func blocos() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_poder_executivo_voce_pode"))

        let executivo = nos.filter { $0.id.hasPrefix("entenda_poder_executivo_") && $0.id != "entenda_poder_executivo_quem" }
        #expect(executivo.map(\.id) == ["faz", "nao_faz", "deve", "voce_pode"].map { "entenda_poder_executivo_\($0)" })
        #expect(executivo.map(\.label) == [
            "Faz: Executa as políticas nacionais e o orçamento federal. Propõe leis, sanciona ou veta.",
            "Não faz: Cuidar do posto de saúde do seu bairro: isso é da prefeitura.",
            "Tem o dever de: Publicar os gastos no Portal da Transparência e prestar contas ao Congresso, com ajuda do TCU.",
            "Você pode: Pedir qualquer informação pública pelo Fala.BR. A resposta tem prazo de 20 dias, prorrogável por mais 10.",
        ])
        #expect(executivo.allSatisfy { !$0.traits.contains(.button) && !$0.cabecalho })
        #expect(no("entenda_poder_executivo_quem", em: nos)?.label == "Presidente, vice e ministérios")
        // O texto do bloco não aparece de novo, solto.
        #expect(!nos.contains { $0.label == "Executa as políticas nacionais e o orçamento federal. Propõe leis, sanciona ou veta." })
    }

    @Test("Segmentado no contrato de abas; trocar pelo elemento (como o VoiceOver) troca cards e contexto, e o segmento continua o mesmo nó")
    func segmentado() async throws {
        let preferences = InMemoryPreferences()
        preferences.set("PB", for: UFNasPreferencias.chave)
        let (window, _) = try montar(preferences: preferences)
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("entenda_contexto"))
        let federal = try #require(no("entenda_esfera_federal", em: antes))
        let estadual = try #require(no("entenda_esfera_estadual", em: antes))
        #expect(federal.label == "Federal")
        #expect(federal.traits.contains(.button) && federal.traits.contains(.selected))
        #expect(estadual.traits.contains(.button) && !estadual.traits.contains(.selected))
        #expect(no("entenda_esfera_municipal", em: antes)?.label == "Municipal")
        #expect([federal, estadual].allSatisfy { $0.frame.height >= 44 })
        #expect(no("entenda_contexto", em: antes)?.label == "Brasil. É o nível que o Monitor acompanha: Câmara e Senado.")

        #expect(estadual.objeto.accessibilityActivate())
        let depois = try await esperarArvore(window) { nos in
            nos.first { $0.id == "entenda_poder_executivo" }?.label == "Executivo: Governo do estado"
        }
        #expect(no("entenda_esfera_estadual", em: depois)?.traits.contains(.selected) == true)
        #expect(no("entenda_esfera_federal", em: depois)?.traits.contains(.selected) == false)
        #expect(no("entenda_contexto", em: depois)?.label == "Paraíba. Aqui é para entender e saber onde cobrar. O Monitor acompanha só o Congresso.")
        #expect(no("entenda_mito", em: depois)?.label == "Mito ou verdade? A polícia que patrulha a rua é federal?")
        // O segmentado continua na mesma posição (o foco do leitor fica nele; os cards trocam embaixo).
        #expect(no("entenda_esfera_estadual", em: depois)?.frame == estadual.frame)
    }

    @Test("Municipal: card tracejado 'não existe' com h2, texto e 'Você pode: …' como um elemento")
    func naoExiste() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("entenda_esfera_municipal"))
        #expect(try #require(no("entenda_esfera_municipal", em: antes)).objeto.accessibilityActivate())
        let nos = try await esperarArvore(window) { nos in
            nos.first { $0.id == "entenda_poder_judiciario" }?.label == "Judiciário: Não existe Judiciário municipal"
        }
        #expect(no("entenda_poder_judiciario", em: nos)?.cabecalho == true)
        #expect(no("entenda_poder_judiciario_faz", em: nos)?.label ==
            "Casos da cidade vão para a Justiça estadual (Tribunal de Justiça). Causas contra a União vão para a Justiça Federal.")
        #expect(no("entenda_poder_judiciario_voce_pode", em: nos)?.label ==
            "Você pode: Procurar o Juizado Especial da sua comarca para pequenas causas, sem advogado até 20 salários mínimos.")
        #expect(no("entenda_poder_judiciario_quem", em: nos) == nil)
        #expect(no("entenda_contexto", em: nos)?.label == "Sua cidade. Aqui é para entender e saber onde cobrar. O Monitor acompanha só o Congresso.")
        #expect(no("entenda_mito", em: nos)?.label == "Mito ou verdade? Vereador pode tapar o buraco da minha rua?")
        #expect(no("entenda_mito_resposta", em: nos)?.label ==
            "Não diretamente. Ele pode mandar uma indicação à prefeitura e cobrar; quem executa a obra é o Executivo.")
    }

    @Test("Link do Legislativo federal: botão ≥ 44 que troca para a aba Explorar sem empilhar")
    func linkParaExplorar() async throws {
        let (window, container) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_poder_legislativo_link"))
        let link = try #require(no("entenda_poder_legislativo_link", em: nos))
        #expect(link.label == "Ver a bancada do seu estado")
        #expect(link.traits.contains(.button))
        #expect(link.frame.height >= 44)
        #expect(no("entenda_poder_executivo_link", em: nos) == nil)
        container.navigation.selectedTab = .entenda
        #expect(link.objeto.accessibilityActivate())
        try await aguardarCondicao { container.navigation.selectedTab == .explorar }
        #expect(container.navigation.router(for: .entenda).path.isEmpty)
        #expect(container.navigation.router(for: .explorar).path.isEmpty)
    }

    @Test("Para saber mais: 3 linhas, cada uma um botão ≥ 52 com o título; tocar empilha a leitura")
    func paraSaberMais() async throws {
        let (window, container) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_leitura_quem-resolve"))
        let linhas = nos.filter { $0.id.hasPrefix("entenda_leitura_") }
        #expect(linhas.map(\.id) == ["direitos-e-deveres", "lei-de-acesso", "quem-resolve"].map { "entenda_leitura_\($0)" })
        #expect(linhas.map(\.label) == [
            "Seus direitos e deveres como cidadão",
            "Como pedir informação pública (Lei de Acesso)",
            "Quem resolve? Do buraco na rua ao INSS",
        ])
        // Arredondamento de ponto flutuante: 51,9999… conta como 52.
        #expect(linhas.allSatisfy { $0.traits.contains(.button) && $0.frame.height.rounded() >= 52 }, "\(linhas.map(\.frame))")
        #expect(try #require(linhas.first).objeto.accessibilityActivate())
        try await aguardarCondicao { container.navigation.router(for: .entenda).path == [.leitura(id: "direitos-e-deveres")] }
    }

    @Test("Mito: h2 único com overline + pergunta; resposta logo depois, como texto")
    func mito() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_mito_resposta"))
        let mito = try #require(nos.firstIndex { $0.id == "entenda_mito" })
        #expect(nos[mito].cabecalho)
        #expect(nos[mito + 1].id == "entenda_mito_resposta")
        #expect(!nos[mito + 1].cabecalho)
    }

    // MARK: - Dynamic Type e tema

    @Test("Tamanho de acessibilidade (AX5): nada passa da largura; blocos e cabeçalhos continuam uma parada cada")
    func tamanhoDeAcessibilidade() async throws {
        let (window, _) = try montar(tamanho: .accessibility5)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_leitura_quem-resolve"))
        #expect(no("entenda_poder_legislativo", em: nos)?.label == "Legislativo: Congresso Nacional")
        #expect(no("entenda_poder_legislativo_faz", em: nos)?.label.hasPrefix("Faz: Cria as leis federais") == true)
        for elemento in nos where !elemento.frame.isEmpty && elemento.frame.height > 1 {
            #expect(elemento.frame.minX >= -0.5 && elemento.frame.maxX <= 393.5, "\(elemento) passa da largura: \(elemento.frame)")
        }
        // Os cabeçalhos crescem com o texto (sem corte numa linha).
        let cabecalho = try #require(no("entenda_poder_judiciario", em: nos))
        #expect(cabecalho.frame.height > 60)
    }

    @Test("Tema escuro: a mesma árvore (cores pelos tokens)")
    func temaEscuro() async throws {
        let (window, _) = try montar(esquema: .dark)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_mito"))
        #expect(no("entenda_mito", em: nos)?.label == "Mito ou verdade? Deputado federal traz dinheiro para a cidade?")
        #expect(no("entenda_poder_executivo", em: nos)?.cabecalho == true)
    }

    // MARK: - Estados

    @Test("Erro sem cache: mensagem e 'Tentar de novo'; sem cards nem contexto")
    func erroSemCache() async throws {
        let (window, _) = try montar(argumentos: ["-fixtures_falha", "YES"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("entenda_erro_tentar"))
        #expect(no("entenda_erro", em: nos)?.label == "Não foi possível carregar o Entenda.")
        let tentar = try #require(no("entenda_erro_tentar", em: nos))
        #expect(tentar.label == "Tentar de novo")
        #expect(tentar.traits.contains(.button))
        #expect(no("entenda_poder_executivo", em: nos) == nil)
        #expect(no("entenda_contexto", em: nos) == nil)
        // O segmentado continua lá.
        #expect(no("entenda_esfera_federal", em: nos) != nil)
    }

    @Test("Offline com cache: 'Mostrando dados salvos' (um elemento) e o conteúdo salvo")
    func offlineComCache() async throws {
        let database = try AppDatabase.inMemory()
        // Primeiro carrega com a rede, gravando o cache; depois abre de novo sem rede.
        do {
            let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: database, preferences: InMemoryPreferences())
            _ = try await container.entendaRepository.buscarEntenda(politica: .padrao)
        }
        let container = AppContainer(
            launchArguments: ["-fixtures_latencia_ms", "0", "-fixtures_falha", "YES"], database: database, preferences: InMemoryPreferences()
        )
        let factory = AppFactory(container: container)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 5_000)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            factory.makeEntenda(router: container.navigation.router(for: .entenda))
        })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let nos = try await esperarArvore(window, tem("entenda_dados_salvos"))
        #expect(no("entenda_dados_salvos", em: nos)?.label == "Mostrando dados salvos")
        #expect(no("entenda_poder_executivo", em: nos)?.label == "Executivo: Presidência da República")
        #expect(no("entenda_erro", em: nos) == nil)
    }

    // MARK: - Leitura

    @Test("Leitura: h1 com o título, seções em h2, itens como texto, 'Fonte' h2, links externos e data por extenso")
    func leitura() async throws {
        let (window, _) = try montar { factory, router in AnyView(factory.makeLeitura(id: "lei-de-acesso", router: router)) }
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("leitura_atualizado"))

        let titulo = try #require(no("leitura_titulo", em: nos))
        #expect(titulo.label == "Como pedir informação pública (Lei de Acesso)")
        #expect(titulo.cabecalho)
        #expect(nos.filter(\.cabecalho).map(\.label) == [
            "Como pedir informação pública (Lei de Acesso)", "Quem pode pedir", "Prazos", "Onde pedir", "Fonte",
        ])
        let itens = nos.filter { $0.id.hasPrefix("leitura_item_") }
        #expect(itens.first?.label == "Qualquer pessoa, sem precisar dizer o motivo.")
        #expect(itens.count == 5)
        #expect(!nos.contains { $0.label == "•" })

        let fonte = try #require(no("leitura_fonte_1", em: nos))
        #expect(fonte.label == "Abre fora do app: Constituição Federal")
        #expect(fonte.traits.contains(.link))
        #expect(!fonte.traits.contains(.button))
        #expect(fonte.frame.height >= 44)
        #expect(no("leitura_fonte_2", em: nos)?.label == "Abre fora do app: Lei de Acesso à Informação (Lei 12.527/2011)")
        #expect(no("leitura_atualizado", em: nos)?.label == "Atualizado em 12 de março de 2027")
    }

    @Test("Leitura em AX5: texto longo sem passar da largura")
    func leituraAX5() async throws {
        let (window, _) = try montar(tamanho: .accessibility5) { factory, router in
            AnyView(factory.makeLeitura(id: "quem-resolve", router: router))
        }
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("leitura_atualizado"))
        for elemento in nos where !elemento.frame.isEmpty && elemento.frame.height > 1 {
            #expect(elemento.frame.minX >= -0.5 && elemento.frame.maxX <= 393.5, "\(elemento) passa da largura: \(elemento.frame)")
        }
    }

    @Test("Leitura inexistente: h1 oculto 'Leitura' e a mensagem, sem 'Tentar de novo'")
    func leituraInexistente() async throws {
        let (window, _) = try montar { factory, router in AnyView(factory.makeLeitura(id: "nao-existe", router: router)) }
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("leitura_erro"))
        #expect(no("leitura_titulo", em: nos)?.label == "Leitura")
        #expect(no("leitura_titulo", em: nos)?.cabecalho == true)
        #expect(no("leitura_erro", em: nos)?.label == "Esta leitura não está disponível.")
        #expect(no("leitura_erro_tentar", em: nos) == nil)
    }
}
