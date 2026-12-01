import Database
import Domain
import FeatureAjustes
import FeatureParticipe
import Foundation
@testable import MonitorCidadao
import Routing
import Storage
import SwiftUI
import Testing
import UIKit

/// Abas Você (telas/05) e Participe (telas/06) renderizadas de verdade, pelas fixtures, no padrão do
/// `EntendaViewA11yTests`: lê a árvore `UIAccessibility` (a que o VoiceOver/XCUITest veem) e confere h1/h2, interruptores
/// com id + nome + papel + estado no mesmo nó, botão Tema com valor, sheet de tema com seleção, links externos (D-33),
/// decorativos fora da árvore, AX5 sem corte, tema escuro e o tema forçado na raiz.
@MainActor
@Suite("Você e Participe: árvore de acessibilidade", .serialized)
struct VoceParticipeViewA11yTests {
    struct No: CustomStringConvertible {
        let label: String
        let valor: String
        let id: String
        let traits: UIAccessibilityTraits
        let frame: CGRect
        let objeto: NSObject

        var cabecalho: Bool { traits.contains(.header) }
        var description: String { "[\(id)] \(label) =\(valor) \(traits.rawValue)" }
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
        preferences: InMemoryPreferences = InMemoryPreferences(),
        importar: Bool = true,
        tela: (AppFactory, AppContainer) -> AnyView = { factory, container in
            AnyView(factory.makeVoce(router: container.navigation.router(for: .voce)))
        }
    ) async throws -> (UIWindow, AppContainer) {
        let container = AppContainer(
            launchArguments: ["-fixtures_latencia_ms", "0"],
            database: try .inMemory(),
            preferences: preferences
        )
        if importar { await container.importacaoDeSeguidos.importar() }
        let factory = AppFactory(container: container)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: tamanho.isAccessibilitySize ? 20_000 : 5_000)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            tela(factory, container)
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
                    label: objeto.accessibilityLabel ?? "", valor: objeto.accessibilityValue ?? "", id: Self.identificador(objeto),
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

    private func no(_ id: String, em nos: [No]) -> No? { nos.first { $0.id == id } }

    private func tem(_ id: String) -> ([No]) -> Bool { { nos in nos.contains { $0.id == id } } }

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

    // MARK: - Você

    @Test("Você: h1 + 4 h2; cartão sem conta é um texto; '3 pessoas que você segue' é um botão que vai ao Início")
    func voceHierarquia() async throws {
        let (window, container) = try await montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_seguindo"))

        #expect(nos.filter(\.cabecalho).map(\.label) == ["Você", "Notificações", "Leitura", "Privacidade", "Sobre"])
        #expect(no("voce_titulo", em: nos)?.cabecalho == true)
        let conta = try #require(no("voce_conta", em: nos))
        #expect(conta.label.hasPrefix("Você usa o Monitor sem conta"))
        #expect(conta.label.contains("Entrar com gov.br chega numa próxima versão."))
        #expect(!conta.traits.contains(.button))

        let seguindo = try #require(no("voce_seguindo", em: nos))
        #expect(seguindo.label == "3 pessoas que você segue")
        #expect(seguindo.traits.contains(.button))
        #expect(seguindo.frame.height >= 48)
        // Número e rótulo não aparecem soltos; ícones e chevrons fora da árvore.
        #expect(!nos.contains { ["3", "pessoas que você segue", "NOTIFICAÇÕES"].contains($0.label) })
        #expect(!nos.contains { $0.traits.contains(.image) }, "\(nos.filter { $0.traits.contains(.image) })")

        container.navigation.selectedTab = .voce
        #expect(seguindo.objeto.accessibilityActivate())
        try await aguardarCondicao { container.navigation.selectedTab == .inicio }
        #expect(container.navigation.router(for: .inicio).path.isEmpty)
    }

    @Test("Sem dado de quem você segue (importação não terminou e nada salvo): a linha não aparece")
    func voceSemSeguindo() async throws {
        let (window, _) = try await montar(importar: false)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_versao"))
        #expect(no("voce_seguindo", em: nos) == nil)
        #expect(no("voce_conta", em: nos) != nil)
    }

    @Test("Interruptores: id, nome fixo, papel e estado no mesmo nó; alternar pelo elemento salva e o nome não muda")
    func voceInterruptores() async throws {
        let preferences = InMemoryPreferences()
        let (window, container) = try await montar(preferences: preferences)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_notif_resumo"))

        let esperados: [(String, String, String)] = [
            ("voce_notif_votos", "Votos de quem eu sigo, assim que a votação termina", "1"),
            ("voce_notif_gastos", "Gastos acima de 10 mil reais, cota parlamentar e diárias", "1"),
            ("voce_notif_resumo", "Resumo da semana, sábado, às 9h", "0"),
            ("voce_modo_dados", "Modo dados, abre perfis já em “Em números”", "0"),
        ]
        for (id, nome, valor) in esperados {
            let interruptor = try #require(no(id, em: nos), "faltou \(id)")
            #expect(interruptor.label == nome)
            #expect(interruptor.valor == valor, "\(id): \(interruptor.valor)")
            #expect(interruptor.traits.contains(.button), "\(interruptor)")
            #expect(interruptor.traits.contains(.toggleButton), "\(interruptor)")
            #expect(interruptor.frame.height >= 44)
        }
        // Título e subtítulo não aparecem soltos.
        #expect(!nos.contains { ["Votos de quem eu sigo", "Assim que a votação termina", "Gastos acima de R$ 10 mil"].contains($0.label) })

        #expect(try #require(no("voce_notif_resumo", em: nos)).objeto.accessibilityActivate())
        let depois = try await esperarArvore(window) { $0.first { $0.id == "voce_notif_resumo" }?.valor == "1" }
        #expect(no("voce_notif_resumo", em: depois)?.label == "Resumo da semana, sábado, às 9h")
        #expect(container.ajustes.notificacao(.resumo))

        #expect(try #require(no("voce_modo_dados", em: depois)).objeto.accessibilityActivate())
        try await aguardarCondicao { container.ajustes.modoDados }
        #expect(preferences.value(for: AjustesNasPreferencias.chaveModoDados))
    }

    @Test("Tamanho do texto é um elemento; Tema é botão com o valor na semântica; Apagar e Sobre são botões; versão real")
    func voceLinhas() async throws {
        let (window, container) = try await montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_versao"))

        let tamanho = try #require(no("voce_tamanho_texto", em: nos))
        #expect(tamanho.label == "Tamanho do texto: segue o ajuste do aparelho")
        #expect(!tamanho.traits.contains(.button))
        #expect(!nos.contains { $0.label == "Segue o aparelho" })

        let tema = try #require(no("voce_tema", em: nos))
        #expect(tema.label == "Tema")
        #expect(tema.valor == "Automático")
        #expect(tema.traits.contains(.button))

        let apagar = try #require(no("voce_apagar", em: nos))
        #expect(apagar.label == "Apagar dados deste aparelho")
        #expect(apagar.objeto.accessibilityHint?.hasPrefix("Apaga o cache") == true)
        #expect(apagar.traits.contains(.button))

        let sobre = nos.filter { $0.id.hasPrefix("voce_leitura_") && $0.id != "voce_leitura_titulo" }
        #expect(sobre.map(\.id) == ["voce_leitura_fontes-e-metodologia", "voce_leitura_como-usamos-ia"])
        #expect(sobre.map(\.label) == ["Fontes e metodologia", "Como usamos IA nos posts"])
        #expect(sobre.allSatisfy { $0.traits.contains(.button) && $0.frame.height.rounded() >= 52 })

        let versao = try #require(no("voce_versao", em: nos))
        #expect(versao.label == "Versão \(container.versao), build \(container.build)")
        #expect(container.versao == Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)

        #expect(try #require(sobre.last).objeto.accessibilityActivate())
        try await aguardarCondicao { container.navigation.router(for: .voce).path == [.leitura(id: "como-usamos-ia")] }
        guard case .leitura(let leitura) = AppFactory(container: container).make(.leitura(id: "como-usamos-ia"), router: container.navigation.router(for: .voce)) else {
            Issue.record("a rota de leitura deveria montar a página de leitura")
            return
        }
        #expect(leitura.id == "como-usamos-ia")
    }

    @Test("Sheet de tema: h1 Tema, Fechar, opções com a atual selecionada; escolher aplica e o botão fala o valor novo")
    func voceSheetTema() async throws {
        let (window, container) = try await montar()
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("voce_tema"))
        #expect(try #require(no("voce_tema", em: antes)).objeto.accessibilityActivate())

        let sheet = try await esperarArvore(window, tem("tema_escuro"))
        #expect(no("tema_sheet_titulo", em: sheet)?.label == "Tema")
        #expect(no("tema_sheet_titulo", em: sheet)?.cabecalho == true)
        let fechar = try #require(no("tema_sheet_fechar", em: sheet))
        #expect(fechar.label == "Fechar")
        #expect(fechar.frame.height >= 44)
        let opcoes = ["tema_auto", "tema_claro", "tema_escuro"].compactMap { no($0, em: sheet) }
        #expect(opcoes.map(\.label) == ["Automático, segue o aparelho", "Claro", "Escuro"])
        #expect(opcoes.map { $0.traits.contains(.selected) } == [true, false, false])
        #expect(opcoes.allSatisfy { $0.traits.contains(.button) && $0.frame.height >= 48 })

        #expect(opcoes[2].objeto.accessibilityActivate())
        try await aguardarCondicao { container.ajustes.tema == .escuro }
        let depois = try await esperarArvore(window) { nos in
            nos.first { $0.id == "voce_tema" }?.valor == "Escuro" && !nos.contains { $0.id == "tema_escuro" }
        }
        #expect(no("voce_tema", em: depois)?.label == "Tema")
        #expect(container.preferences.value(for: AjustesNasPreferencias.chaveTema) == .escuro)
    }

    @Test("Apagar dados: limpa cache e preferências (UF do Explorar volta a PB, tema automático), mantém quem você segue")
    func voceApagarDados() async throws {
        let preferences = InMemoryPreferences()
        preferences.set("PE", for: UFNasPreferencias.chave)
        preferences.set(TemaDoApp.escuro, for: AjustesNasPreferencias.chaveTema)
        let (window, container) = try await montar(preferences: preferences)
        defer { window.isHidden = true }
        _ = try await container.entendaRepository.buscarEntenda(politica: .padrao)
        #expect(await container.entendaRepository.entendaSalvo() != nil)
        #expect(container.ajustes.tema == .escuro)

        await container.apagarDados.apagar()

        #expect(await container.entendaRepository.entendaSalvo() == nil)
        #expect(container.preferenciaDeUF.ufSalva() == "PB")
        #expect(container.ajustes.tema == .auto)
        #expect(container.ajustes.colorScheme == nil)
        #expect(try await container.database.seguidos().count == 3)
        // A linha de seguidos continua com o mesmo número.
        let nos = try await esperarArvore(window, tem("voce_seguindo"))
        #expect(no("voce_seguindo", em: nos)?.label == "3 pessoas que você segue")
    }

    @Test("Você em AX5: nada passa da largura; interruptores continuam um nó com nome e estado")
    func voceAX5() async throws {
        let (window, _) = try await montar(tamanho: .accessibility5)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_versao"))
        for elemento in nos where !elemento.frame.isEmpty && elemento.frame.height > 1 {
            #expect(elemento.frame.minX >= -0.5 && elemento.frame.maxX <= 393.5, "\(elemento) passa da largura: \(elemento.frame)")
        }
        #expect(no("voce_notif_gastos", em: nos)?.label == "Gastos acima de 10 mil reais, cota parlamentar e diárias")
        #expect(no("voce_notif_gastos", em: nos)?.valor == "1")
        #expect(no("voce_tema", em: nos)?.valor == "Automático")
    }

    @Test("Você no tema escuro: a mesma árvore")
    func voceEscuro() async throws {
        let (window, _) = try await montar(esquema: .dark)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("voce_seguindo"))
        #expect(nos.filter(\.cabecalho).count == 5)
        #expect(no("voce_notif_votos", em: nos)?.valor == "1")
    }

    @Test("Tema forçado na raiz vence o aparelho e muda na hora; automático volta a seguir o aparelho")
    func temaNaRaiz() async throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory(), preferences: InMemoryPreferences())
        let factory = AppFactory(container: container)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(factory: factory, navigation: container.navigation, ajustes: container.ajustes))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let estilo = { window.rootViewController?.view.traitCollection.userInterfaceStyle }
        try await aguardarCondicao { estilo() == .light }   // simulador no claro

        container.ajustes.tema = .escuro
        try await aguardarCondicao { estilo() == .dark }
        #expect(estilo() == .dark)

        container.ajustes.tema = .auto
        try await aguardarCondicao { estilo() == .light }
        #expect(estilo() == .light)
    }

    // MARK: - Participe

    private func montarParticipe(tamanho: DynamicTypeSize = .large, esquema: ColorScheme = .light) async throws -> UIWindow {
        try await montar(tamanho: tamanho, esquema: esquema, importar: false) { factory, container in
            AnyView(factory.makeParticipe(router: container.navigation.router(for: .participe)))
        }.0
    }

    @Test("Participe: h1 + 2 h2; card Em breve com um elemento por parágrafo; chip e ícones fora da árvore")
    func participeHierarquia() async throws {
        let window = try await montarParticipe()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("participe_link_senado"))

        #expect(nos.filter(\.cabecalho).map(\.label) == ["Participe", "Consultas sobre os projetos", "Mais jeitos de agir"])
        #expect(no("participe_titulo", em: nos)?.cabecalho == true)
        #expect(no("participe_em_breve", em: nos)?.cabecalho == true)
        #expect(no("participe_subtitulo", em: nos)?.label == "Sua opinião conta. A gente mostra para onde ela vai.")
        #expect(no("participe_em_breve_texto", em: nos)?.label.hasPrefix("Aqui você vai poder dizer o que acha") == true)
        #expect(no("participe_em_breve_nota", em: nos)?.label == "Opinião, não pesquisa: sem valor estatístico. Não é plebiscito oficial.")
        #expect(!nos.contains { $0.label == "Em breve" || $0.label == "EM BREVE" })
        #expect(!nos.contains { $0.traits.contains(.image) })
    }

    @Test("Participe: cada canal é um link (não botão) ≥ 64 com o texto visível primeiro e 'Abre fora do app' no fim")
    func participeLinks() async throws {
        let window = try await montarParticipe()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("participe_link_senado"))
        let camara = try #require(no("participe_link_camara", em: nos))
        let senado = try #require(no("participe_link_senado", em: nos))
        #expect(camara.label == "Opinar na enquete oficial da Câmara. Cada projeto tem a sua, no site da Câmara. Abre fora do app")
        #expect(senado.label == "Propor uma ideia de lei. No e-Cidadania do Senado; com 20 mil apoios, vira sugestão. Abre fora do app")
        for link in [camara, senado] {
            #expect(link.traits.contains(.link))
            #expect(!link.traits.contains(.button))
            #expect(link.frame.height.rounded() >= 64, "\(link.frame)")
        }
        #expect(!nos.contains { $0.label == "Opinar na enquete oficial da Câmara" })
    }

    @Test("Participe em AX5 e no escuro: nada passa da largura, mesma árvore")
    func participeAX5Escuro() async throws {
        let window = try await montarParticipe(tamanho: .accessibility5, esquema: .dark)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("participe_link_senado"))
        for elemento in nos where !elemento.frame.isEmpty && elemento.frame.height > 1 {
            #expect(elemento.frame.minX >= -0.5 && elemento.frame.maxX <= 393.5, "\(elemento) passa da largura: \(elemento.frame)")
        }
        #expect(nos.filter(\.cabecalho).count == 3)
    }

    // MARK: - Deep links

    @Test("Deep links voce e participe selecionam a aba e a factory monta as raízes reais")
    func deepLinks() throws {
        let container = AppContainer(launchArguments: ["-fixtures_latencia_ms", "0"], database: try .inMemory(), preferences: InMemoryPreferences())
        let factory = AppFactory(container: container)
        #expect(container.navigation.open(url: try #require(URL(string: "monitorcidadao://voce"))))
        #expect(container.navigation.selectedTab == .voce)
        guard case .voce = factory.makeRaiz(.voce, router: container.navigation.router(for: .voce)) else {
            Issue.record("raiz da aba Você")
            return
        }
        #expect(container.navigation.open(url: try #require(URL(string: "monitorcidadao://participe"))))
        #expect(container.navigation.selectedTab == .participe)
    }
}
