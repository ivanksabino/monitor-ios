import Domain
import FeatureExplorar
import Foundation
@testable import MonitorCidadao
import Routing
import Storage
import SwiftUI
import Testing
import UIKit

/// Aba Explorar (telas/03-explorar.md) renderizada de verdade, pelas fixtures, no padrão do `DinheiroViewA11yTests`:
/// lê a árvore `UIAccessibility` (a que o VoiceOver/XCUITest veem) e confere títulos e níveis, uma parada por linha,
/// contrato de abas do segmentado, nomes, estados, identificadores, decorativos fora da árvore, a sheet "Seu estado",
/// a busca e a tela Bancada.
@MainActor
@Suite("ExplorarView: árvore de acessibilidade", .serialized)
struct ExplorarViewA11yTests {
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
        tela: (AppFactory, Router) -> AnyView = { factory, router in AnyView(factory.makeExplorar(router: router)) }
    ) throws -> (UIWindow, AppContainer) {
        let container = AppContainer(
            launchArguments: ["-fixtures_latencia_ms", "0"] + argumentos,
            database: try .inMemory(),
            preferences: InMemoryPreferences()
        )
        let factory = AppFactory(container: container)
        let router = container.navigation.router(for: .explorar)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Janela alta: a tela inteira cabe sem rolar (as grades e listas são preguiçosas).
        window.frame = CGRect(x: 0, y: 0, width: 393, height: tamanho.isAccessibilitySize ? 14_000 : 4_000)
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

    private func campoDeTexto(em view: UIView) -> UITextField? {
        if let campo = view as? UITextField { return campo }
        for sub in view.subviews { if let achado = campoDeTexto(em: sub) { return achado } }
        return nil
    }

    // MARK: - Conteúdo (PB, Câmara)

    @Test("Hierarquia: h1 Explorar → h2 bancada → h3 do grupo → h2 temas → h2 listas; sem foco forçado")
    func hierarquia() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_pessoa_cam-1001"))

        let titulo = try #require(no("explorar_titulo", em: nos))
        #expect(titulo.label == "Explorar")
        #expect(titulo.cabecalho)
        let titulos = nos.filter(\.cabecalho).map(\.label)
        #expect(titulos == ["Explorar", "Sua bancada em Brasília", "Deputados federais, 12 da Paraíba", "Por tema", "Listas para fiscalizar"],
                "títulos: \(titulos)")
        let grupo = try #require(no("explorar_grupo_titulo", em: nos))
        #expect(grupo.cabecalho)
        // Overline e total não aparecem soltos.
        #expect(!nos.contains { $0.label == "DEPUTADOS FEDERAIS" || $0.label == "12 da Paraíba" })
    }

    @Test("Cabeçalho: campo 'Buscar' (searchField), 'Seu estado: Paraíba' e 'Mudar estado' em duas paradas")
    func cabecalho() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_mudar_uf"))

        let busca = try #require(no("explorar_busca", em: nos))
        #expect(busca.label == "Buscar")
        #expect(busca.traits.contains(.searchField))
        #expect(no("explorar_busca_limpar", em: nos) == nil)
        #expect(no("explorar_uf", em: nos)?.label == "Seu estado: Paraíba")
        let mudar = try #require(no("explorar_mudar_uf", em: nos))
        #expect(mudar.label == "Mudar estado")
        #expect(mudar.traits.contains(.button))
        #expect(mudar.frame.height >= 44)
        // Lupa e alfinete decorativos.
        #expect(!nos.contains { ["magnifyingglass", "mappin.and.ellipse", "Pesquisar", "Search"].contains($0.label) })
    }

    @Test("Segmentado Câmara/Senado no contrato de abas; trocar pelo elemento (como o VoiceOver) mostra os senadores")
    func segmentado() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("explorar_pessoa_cam-1001"))
        let camara = try #require(no("explorar_casa_camara", em: antes))
        let senado = try #require(no("explorar_casa_senado", em: antes))
        #expect(camara.label == "Câmara")
        #expect(camara.traits.contains(.button) && camara.traits.contains(.selected))
        #expect(senado.traits.contains(.button) && !senado.traits.contains(.selected))
        #expect(camara.frame.height >= 44)

        #expect(senado.objeto.accessibilityActivate())
        let depois = try await esperarArvore(window) { nos in
            nos.first { $0.id == "explorar_grupo_titulo" }?.label == "Senadores, 3 da Paraíba"
        }
        #expect(no("explorar_casa_senado", em: depois)?.traits.contains(.selected) == true)
        #expect(no("explorar_casa_camara", em: depois)?.traits.contains(.selected) == false)
        #expect(no("explorar_ver_todos", em: depois)?.label == "Ver os 3 senadores da Paraíba")
        #expect(depois.filter { $0.id.hasPrefix("explorar_pessoa_") }.count == 3)
    }

    @Test("Card da bancada: 3 linhas, cada uma um botão com o texto completo; avatar fora; Ver todos com contexto")
    func cardBancada() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_ver_todos"))

        let pessoas = nos.filter { $0.id.hasPrefix("explorar_pessoa_") }
        #expect(pessoas.map(\.id) == ["explorar_pessoa_cam-1001", "explorar_pessoa_cam-1003", "explorar_pessoa_cam-1002"])
        let ana = try #require(pessoas.first)
        #expect(ana.label == "Ana Ribeiro, Deputada federal, PEX, 92% de presença")
        #expect(ana.traits.contains(.button))
        #expect(ana.frame.height >= 64)
        // Nada da linha solto na árvore.
        #expect(!nos.contains { ["AR", "Ana Ribeiro", "92%", "presença", "Deputada federal · PEX"].contains($0.label) })
        let verTodos = try #require(no("explorar_ver_todos", em: nos))
        #expect(verTodos.label == "Ver os 12 deputados da Paraíba")
        #expect(verTodos.traits.contains(.button))
        #expect(verTodos.frame.height >= 44)
    }

    @Test("Entenda, temas e listas: um botão cada, com o nome do contrato; nota é texto")
    func entendaTemasListas() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_listas_nota"))

        let entenda = try #require(no("explorar_entenda", em: nos))
        #expect(entenda.label == "E o vereador? E o deputado estadual? O Monitor acompanha só o Congresso. Para entender o que cada um faz e como cobrar, veja o Entenda.")
        #expect(entenda.traits.contains(.button))

        let temas = nos.filter { $0.id.hasPrefix("explorar_tema_") }
        #expect(temas.map(\.id) == ["saude", "educacao", "transporte", "seguranca", "meio_ambiente", "impostos"].map { "explorar_tema_\($0)" })
        #expect(temas.first?.label == "Saúde, em breve")
        #expect(temas.allSatisfy { $0.traits.contains(.button) && $0.frame.height >= 44 })
        // Duas colunas no tamanho padrão.
        #expect(Set(temas.map { Int($0.frame.minX) }).count == 2)

        let listas = nos.filter { $0.id.hasPrefix("explorar_lista_") }
        #expect(listas.count == 4)
        #expect(listas.first?.label == "Quem mais faltou. Deputados da Paraíba, Câmara, em breve")
        #expect(listas.allSatisfy { $0.traits.contains(.button) })
        // Sem número nem data fictícios na tela (D-43).
        let semNumero = (temas + listas).allSatisfy { no in
            no.label.hasSuffix(", em breve") && !no.label.contains { $0.isNumber }
        }
        #expect(semNumero)
        let nota = try #require(no("explorar_listas_nota", em: nos))
        #expect(!nota.traits.contains(.button) && !nota.cabecalho)
    }

    @Test("Tocar numa pessoa empilha o Perfil na pilha da aba Explorar; Ver todos empilha a Bancada")
    func navegacao() async throws {
        let (window, container) = try montar()
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_ver_todos"))
        let router = container.navigation.router(for: .explorar)
        #expect(try #require(no("explorar_pessoa_cam-1001", em: nos)).objeto.accessibilityActivate())
        try await aguardarCondicao { router.path == [.perfil("cam-1001")] }
        router.popToRoot()
        let depois = try await esperarArvore(window, tem("explorar_ver_todos"))
        #expect(try #require(no("explorar_ver_todos", em: depois)).objeto.accessibilityActivate())
        try await aguardarCondicao { router.path == [.bancada(uf: "PB", casa: .camara)] }
    }

    @Test("Tamanho de acessibilidade (AX5): temas em 1 coluna; linha da pessoa continua uma parada só")
    func tamanhoDeAcessibilidade() async throws {
        let (window, _) = try montar(tamanho: .accessibility5)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window) { tem("explorar_tema_impostos")($0) && tem("explorar_pessoa_cam-1001")($0) }
        let temas = nos.filter { $0.id.hasPrefix("explorar_tema_") }
        #expect(temas.count == 6)
        #expect(Set(temas.map { Int($0.frame.minX) }).count == 1)
        #expect(no("explorar_pessoa_cam-1001", em: nos)?.label == "Ana Ribeiro, Deputada federal, PEX, 92% de presença")
        // Nada sai da largura da tela.
        for elemento in nos where !elemento.frame.isEmpty {
            #expect(elemento.frame.maxX <= 393.5, "\(elemento) passa da largura: \(elemento.frame)")
        }
    }

    @Test("Tema escuro: a mesma árvore (cores pelos tokens)")
    func temaEscuro() async throws {
        let (window, _) = try montar(esquema: .dark)
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_grupo_titulo"))
        #expect(no("explorar_grupo_titulo", em: nos)?.label == "Deputados federais, 12 da Paraíba")
    }

    // MARK: - Estados

    @Test("Erro sem cache: mensagem e 'Tentar de novo'; o resto da tela continua")
    func erroSemCache() async throws {
        let (window, _) = try montar(argumentos: ["-fixtures_falha", "YES"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("explorar_erro_tentar"))
        #expect(no("explorar_erro", em: nos)?.label == "Não foi possível carregar a bancada.")
        #expect(no("explorar_erro_tentar", em: nos)?.label == "Tentar de novo")
        #expect(no("explorar_entenda", em: nos) != nil)
        #expect(no("explorar_tema_saude", em: nos) != nil)
        #expect(no("explorar_grupo_titulo", em: nos) == nil)
    }

    // MARK: - Sheet "Seu estado"

    @Test("Sheet: h1 'Seu estado', 27 UFs com o selecionado na semântica, Fechar ≥ 44; escolher PE troca a bancada")
    func sheetUF() async throws {
        let (window, container) = try montar()
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window, tem("explorar_pessoa_cam-1001"))
        #expect(try #require(no("explorar_mudar_uf", em: antes)).objeto.accessibilityActivate())

        let sheet = try await esperarArvore(window, tem("uf_TO"))
        let titulo = try #require(no("uf_sheet_titulo", em: sheet))
        #expect(titulo.label == "Seu estado")
        #expect(titulo.cabecalho)
        let ufs = sheet.filter { $0.id.hasPrefix("uf_") && $0.id.count == 5 }
        #expect(ufs.count == 27)
        #expect(ufs.first?.label == "Acre")
        #expect(ufs.last?.label == "Tocantins")
        let pb = try #require(no("uf_PB", em: sheet))
        #expect(pb.label == "Paraíba")
        #expect(pb.traits.contains(.selected) && pb.traits.contains(.button))
        #expect(ufs.filter { $0.traits.contains(.selected) }.count == 1)
        #expect(ufs.allSatisfy { $0.frame.height >= 44 })
        let fechar = try #require(no("uf_sheet_fechar", em: sheet))
        #expect(fechar.frame.width >= 44 && fechar.frame.height >= 44, "\(fechar.frame)")

        #expect(try #require(no("uf_PE", em: sheet)).objeto.accessibilityActivate())
        let depois = try await esperarArvore(window) { nos in
            nos.first { $0.id == "explorar_uf" }?.label == "Seu estado: Pernambuco"
                && nos.first { $0.id == "explorar_grupo_titulo" }?.label == "Deputados federais, 5 de Pernambuco"
                && !nos.contains { $0.id == "uf_TO" }
        }
        #expect(no("explorar_ver_todos", em: depois)?.label == "Ver os 5 deputados de Pernambuco")
        #expect(container.preferenciaDeUF.ufSalva() == "PE")
    }

    // MARK: - Busca

    @Test("Busca 'ana': resultado com a UF no nome, 'Limpar busca' aparece; limpar volta ao conteúdo")
    func busca() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        _ = try await esperarArvore(window, tem("explorar_pessoa_cam-1001"))
        let campo = try #require(campoDeTexto(em: window))
        campo.becomeFirstResponder()
        campo.insertText("ana")

        let nos = try await esperarArvore(window, tem("busca_resultado_cam-1001"))
        let ana = try #require(no("busca_resultado_cam-1001", em: nos))
        #expect(ana.label == "Ana Ribeiro, Deputada federal, PEX, Paraíba, 92% de presença")
        #expect(ana.traits.contains(.button))
        #expect(nos.contains { $0.cabecalho && $0.label == "Resultados da busca" })
        // O conteúdo normal saiu.
        #expect(no("explorar_grupo_titulo", em: nos) == nil)
        let limpar = try #require(no("explorar_busca_limpar", em: nos))
        #expect(limpar.label == "Limpar busca")
        #expect(limpar.frame.width >= 44 && limpar.frame.height >= 44)

        #expect(limpar.objeto.accessibilityActivate())
        let depois = try await esperarArvore(window, tem("explorar_grupo_titulo"))
        #expect(no("explorar_busca_limpar", em: depois) == nil)
        #expect(campo.text?.isEmpty == true)
        campo.resignFirstResponder()
    }

    @Test("Busca sem resultado: texto do contrato com o termo (busca_vazio)")
    func buscaVazia() async throws {
        let (window, _) = try montar()
        defer { window.isHidden = true }
        _ = try await esperarArvore(window, tem("explorar_pessoa_cam-1001"))
        let campo = try #require(campoDeTexto(em: window))
        campo.becomeFirstResponder()
        campo.insertText("fulano")
        let nos = try await esperarArvore(window, tem("busca_vazio"))
        #expect(no("busca_vazio", em: nos)?.label == "Ninguém encontrado para “fulano”. A busca é por nome, partido ou estado.")
        campo.resignFirstResponder()
    }

    // MARK: - Bancada e Em breve

    @Test("Bancada PB/Câmara: h1, os 12 deputados (uma parada cada) e o fim 'Você viu os 12 deputados da Paraíba'")
    func telaBancada() async throws {
        let (window, _) = try montar { factory, router in
            AnyView(factory.makeBancada(uf: "PB", casa: .camara, router: router))
        }
        defer { window.isHidden = true }
        // Espera a página 2 assentar no layout (linhas recém-chegadas ainda podem estar com a altura da inserção).
        let nos = try await esperarArvore(window) { nos in
            let linhas = nos.filter { $0.id.hasPrefix("bancada_pessoa_") }
            return nos.contains { $0.id == "bancada_fim" } && linhas.count == 12 && linhas.allSatisfy { $0.frame.height >= 64 }
        }
        let titulo = try #require(no("bancada_titulo", em: nos))
        #expect(titulo.label == "Deputados federais da Paraíba")
        #expect(titulo.cabecalho)
        let pessoas = nos.filter { $0.id.hasPrefix("bancada_pessoa_") }
        #expect(pessoas.count == 12)
        #expect(pessoas.allSatisfy { $0.traits.contains(.button) && $0.frame.height >= 64 }, "\(pessoas.map(\.frame))")
        #expect(pessoas.first?.label == "Ana Ribeiro, Deputada federal, PEX, 92% de presença")
        #expect(no("bancada_fim", em: nos)?.label == "Você viu os 12 deputados da Paraíba")
    }

    @Test("Em breve: h1 com o título recebido e o texto do contrato")
    func emBreve() async throws {
        let (window, _) = try montar { factory, router in
            AnyView(factory.makeEmBreve(titulo: "Saúde", router: router))
        }
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window, tem("em_breve_texto"))
        let titulo = try #require(no("em_breve_titulo", em: nos))
        #expect(titulo.label == "Saúde")
        #expect(titulo.cabecalho)
        #expect(no("em_breve_texto", em: nos)?.label == "Esta lista chega na próxima versão. Enquanto isso, a bancada do seu estado está no Explorar.")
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
}
