import Database
import Domain
import FeaturePerfil
import Foundation
@testable import MonitorCidadao
import Routing
import SwiftUI
import Testing
import UIKit

/// D-20: acessibilidade da `PerfilView` renderizada de verdade (fixtures, janela do app hospedeiro).
/// Lê a árvore que o VoiceOver/XCUITest enxergam (`UIAccessibility`) e confere títulos, identificadores e traits
/// do contrato da tela 01 e das decisões D-15/D-16.
@MainActor
@Suite("PerfilView: árvore de acessibilidade", .serialized)
struct PerfilViewA11yTests {
    struct No: CustomStringConvertible {
        let label: String
        let id: String
        let traits: UIAccessibilityTraits

        var cabecalho: Bool { traits.contains(.header) }
        var description: String { "[\(id)] \(label) \(traits.rawValue)" }
    }

    // MARK: - Apoio

    /// O SwiftUI só monta a árvore de acessibilidade com a acessibilidade do app ligada (como com o VoiceOver
    /// ou a automação de UI). Liga pela `libAccessibility` do simulador; só no alvo de teste.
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

    private func montar(_ argumentos: [String], database: AppDatabase? = nil) throws -> (UIWindow, AppContainer) {
        let container = AppContainer(launchArguments: argumentos, database: try database ?? .inMemory())
        let factory = AppFactory(container: container)
        let router = Router()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // Janela alta: a lista preguiçosa renderiza mais itens de uma vez.
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 2600)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            factory.makePerfil("cam-1001", router: router)
        })
        window.makeKeyAndVisible()
        return (window, container)
    }

    private func arvore(_ window: UIWindow) -> [No] {
        var nos: [No] = []
        var visitados = Set<ObjectIdentifier>()
        func visitar(_ objeto: NSObject) {
            guard visitados.insert(ObjectIdentifier(objeto)).inserted else { return }
            if objeto.isAccessibilityElement {
                let id = Self.identificador(objeto)
                nos.append(No(label: objeto.accessibilityLabel ?? "", id: id, traits: objeto.accessibilityTraits))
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

    /// Id do elemento. Os nós do SwiftUI respondem a `accessibilityIdentifier` sem declarar o protocolo.
    private static func identificador(_ objeto: NSObject) -> String {
        if let id = (objeto as? UIAccessibilityIdentification)?.accessibilityIdentifier, !id.isEmpty { return id }
        let seletor = NSSelectorFromString("accessibilityIdentifier")
        guard objeto.responds(to: seletor) else { return "" }
        return objeto.perform(seletor)?.takeUnretainedValue() as? String ?? ""
    }

    /// Espera a árvore satisfazer `condicao` (a tela carrega pelas fixtures, fora do teste).
    private func esperarArvore(_ window: UIWindow, timeout: Duration = .seconds(10), _ condicao: ([No]) -> Bool) async throws -> [No] {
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

    // MARK: - Perfil carregado

    @Test("Carregado: h1 do nome, h2 ocultos das seções, ids e traits dos controles")
    func carregado() async throws {
        let (window, _) = try montar(["-fixtures_latencia_ms", "0"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window) { nos in
            nos.contains { $0.id == "perfil_nome" } && nos.contains { $0.label == "Posts" && $0.cabecalho }
        }

        // Nome = único h1 da tela.
        let nome = try #require(no("perfil_nome", em: nos))
        #expect(nome.label == "Ana Ribeiro")
        #expect(nome.cabecalho)
        #expect(nos.filter { $0.cabecalho && $0.label == "Perfil" }.isEmpty)

        // h2 visualmente ocultos (D-15): continuam no rotor de títulos.
        #expect(nos.contains { $0.label == "Resumo do mandato em 2027" && $0.cabecalho })
        #expect(nos.contains { $0.label == "Posts" && $0.cabecalho })

        // Controles: botão, id estável e nome.
        let voltar = try #require(no("perfil_voltar", em: nos))
        #expect(voltar.traits.contains(.button))
        #expect(voltar.label == "Voltar")
        let compartilhar = try #require(no("perfil_compartilhar", em: nos))
        #expect(compartilhar.traits.contains(.button))
        #expect(compartilhar.label.contains("Ana Ribeiro"))
        let seguir = try #require(no("perfil_seguir", em: nos))
        #expect(seguir.traits.contains(.button))
        #expect(seguir.label == "Seguir Ana Ribeiro")
        #expect(no("perfil_alertas", em: nos)?.traits.contains(.button) == true)

        // Segmentado: botões, o selecionado com `.selected`.
        let resumo = try #require(no("perfil_segmento_resumo", em: nos))
        let numeros = try #require(no("perfil_segmento_numeros", em: nos))
        #expect(resumo.traits.contains(.button) && resumo.traits.contains(.selected))
        #expect(numeros.traits.contains(.button) && !numeros.traits.contains(.selected))

        // Stat cards: um elemento cada, com label humano e sem trait de título.
        let presenca = try #require(no("perfil_stat_presenca", em: nos))
        #expect(presenca.label == "92% de presença")
        #expect(!presenca.cabecalho)

        // Seções: a de Posts selecionada.
        let secaoPosts = try #require(no("perfil_secao_posts", em: nos))
        #expect(secaoPosts.traits.contains(.selected))

        // Ids que não podem mudar (contrato da tela 01).
        for id in ["perfil_voltar", "perfil_compartilhar", "perfil_nome", "perfil_seguir", "perfil_alertas",
                   "perfil_segmento_resumo", "perfil_segmento_numeros", "perfil_stat_presenca", "perfil_stat_projetos",
                   "perfil_stat_cota", "perfil_stat_emendas", "perfil_secao_posts", "perfil_secao_sobre"] {
            #expect(no(id, em: nos) != nil, "faltou \(id)")
        }
    }

    @Test("Em números: h2 oculto 'Números do mandato'; a presença é imagem, não cabeçalho")
    func emNumeros() async throws {
        let (window, _) = try montar(["-fixtures_latencia_ms", "0"])
        defer { window.isHidden = true }
        let antes = try await esperarArvore(window) { $0.contains { $0.id == "perfil_segmento_numeros" } }
        _ = antes
        // Toca no segmento pelo próprio elemento de acessibilidade (o que o VoiceOver faria).
        let elemento = try #require(elementoAcessivel(id: "perfil_segmento_numeros", em: window))
        #expect(elemento.accessibilityActivate())

        let nos = try await esperarArvore(window) { $0.contains { $0.id == "perfil_presenca" } }
        #expect(nos.contains { $0.label == "Números do mandato" && $0.cabecalho })
        let presenca = try #require(no("perfil_presenca", em: nos))
        #expect(presenca.traits.contains(.image))
        #expect(!presenca.cabecalho)
        #expect(presenca.label == "Presente em 18 dos últimos 20 dias com sessão; ausente no 6º e no 15º")
        // O overline "Presença · últimos 20 dias com sessão" não vira título nem parada própria.
        #expect(!nos.contains { $0.cabecalho && $0.label.lowercased().contains("presença") })
        #expect(no("perfil_segmento_numeros", em: nos)?.traits.contains(.selected) == true)
    }

    // MARK: - Números que podem faltar (D-39)

    /// Perfil servido pelo cache (a rede fica presa na latência): o JSON é o do contrato, sem os campos pedidos.
    private func montarDoCache(_ campos: String, segmento: String? = nil) async throws -> (UIWindow, [No]) {
        let database = try AppDatabase.inMemory()
        try await database.salvarPessoa(PessoaRecord(
            id: "cam-1001", nome: "Ana Ribeiro",
            dados: """
            {"id":"cam-1001","nome":"Ana Ribeiro","cargo":"deputada_federal","partido":"PEX","uf":"PB","iniciais":"AR",
             "em_exercicio":true,"mandato":{"inicio":2027,"fim":2031}\(campos),"atualizado_em":"2027-03-12T18:40:00-03:00"}
            """,
            atualizadoEm: .now, salvoEm: .now
        ))
        let (window, _) = try montar(["-fixtures_latencia_ms", "30000"], database: database)
        var nos = try await esperarArvore(window) { $0.contains { $0.id == "perfil_segmento_numeros" } }
        if let segmento {
            #expect(try #require(elementoAcessivel(id: segmento, em: window)).accessibilityActivate())
            nos = try await esperarArvore(window) { $0.contains { $0.id == segmento && $0.traits.contains(.selected) } }
        }
        return (window, nos)
    }

    /// Paradas entre o segmentado e os chips de seção: o conteúdo do segmento.
    private func conteudoDoSegmento(_ nos: [No]) throws -> [No] {
        let inicio = try #require(nos.firstIndex { $0.id == "perfil_segmento_numeros" })
        let fim = try #require(nos.firstIndex { $0.id == "perfil_secao_posts" })
        try #require(inicio < fim)
        return Array(nos[(inicio + 1)..<fim])
    }

    @Test("Sem números: cada segmento é uma parada só, sem título, e o segmentado continua", arguments: [
        ("perfil_segmento_resumo", ""), ("perfil_segmento_numeros", ""),
        ("perfil_segmento_resumo", #","resumo":{"ano":2027},"numeros":{"fontes":["TSE"]}"#),
        ("perfil_segmento_numeros", #","resumo":{"ano":2027},"numeros":{"fontes":["TSE"]}"#),
    ])
    func segmentoSemNumeros(segmento: String, campos: String) async throws {
        let (window, nos) = try await montarDoCache(campos, segmento: segmento == "perfil_segmento_resumo" ? nil : segmento)
        defer { window.isHidden = true }
        let conteudo = try conteudoDoSegmento(nos)
        #expect(conteudo.map(\.id) == ["perfil_numeros_indisponiveis"], "\(conteudo)")
        #expect(conteudo.first?.label == "Ainda não temos estes números.")
        #expect(conteudo.first?.cabecalho == false)
        #expect(no("perfil_segmento_resumo", em: nos) != nil)
        // O chip "1º mandato" some do grupo de status.
        #expect(nos.contains { $0.label.contains("Mandato 2027") })
        #expect(!nos.contains { $0.label.contains("º mandato") })
    }

    @Test("Resumo parcial: o card ausente não vira parada; o zero real fica")
    func resumoParcial() async throws {
        let (window, nos) = try await montarDoCache(#","resumo":{"ano":2027,"presenca_pct":0,"emendas_empenhadas_centavos":840000000}"#)
        defer { window.isHidden = true }
        let conteudo = try conteudoDoSegmento(nos)
        #expect(conteudo.count == 3, "\(conteudo)")   // h2 oculto + 2 cards
        #expect(conteudo.filter(\.cabecalho).map(\.label) == ["Resumo do mandato em 2027"])
        #expect(conteudo.map(\.id).filter { $0.hasPrefix("perfil_stat_") } == ["perfil_stat_presenca", "perfil_stat_emendas"])
        #expect(no("perfil_stat_presenca", em: nos)?.label == "0% de presença")
        #expect(no("perfil_stat_emendas", em: nos)?.label == "8,4 milhões de reais em emendas empenhadas")
    }

    @Test("Em números parcial: só as linhas com dado, sem grade e sem rodapé de fontes")
    func numerosParcial() async throws {
        let (window, nos) = try await montarDoCache(#","numeros":{"votou_com_partido_pct":94}"#, segmento: "perfil_segmento_numeros")
        defer { window.isHidden = true }
        #expect(try conteudoDoSegmento(nos).map(\.label) == ["Números do mandato", "Votou com o partido em 94% das votações"])
    }

    @Test("Em números com um dia só: a grade fala o último dia com sessão (D-46)")
    func presencaDeUmDia() async throws {
        let (window, nos) = try await montarDoCache(#","numeros":{"presenca_ultimas":[false]}"#, segmento: "perfil_segmento_numeros")
        defer { window.isHidden = true }
        #expect(try conteudoDoSegmento(nos).map(\.label) == ["Números do mandato", "Ausente no último dia com sessão"])
    }

    // MARK: - Estados sem perfil (D-16)

    @Test("Carregando: h1 oculto 'Perfil' (perfil_titulo), esqueleto e sem Compartilhar")
    func carregando() async throws {
        let (window, _) = try montar(["-fixtures_latencia_ms", "30000"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window) { $0.contains { $0.id == "perfil_carregando" } }

        let titulo = try #require(no("perfil_titulo", em: nos))
        #expect(titulo.label == "Perfil")
        #expect(titulo.cabecalho)
        #expect(no("perfil_carregando", em: nos)?.label == "Carregando perfil")
        #expect(no("perfil_voltar", em: nos) != nil)
        #expect(no("perfil_compartilhar", em: nos) == nil)
    }

    @Test("Erro sem cache: h1 oculto 'Perfil', mensagem em perfil_erro (texto, não título) e sem Compartilhar")
    func erro() async throws {
        let (window, _) = try montar(["-fixtures_falha", "YES", "-fixtures_latencia_ms", "0"])
        defer { window.isHidden = true }
        let nos = try await esperarArvore(window) { $0.contains { $0.id == "perfil_erro" } }

        let titulo = try #require(no("perfil_titulo", em: nos))
        #expect(titulo.label == "Perfil")
        #expect(titulo.cabecalho)
        let mensagem = try #require(no("perfil_erro", em: nos))
        #expect(!mensagem.cabecalho)
        #expect(!mensagem.label.isEmpty)
        #expect(no("perfil_erro_tentar", em: nos)?.traits.contains(.button) == true)
        #expect(no("perfil_compartilhar", em: nos) == nil)
        #expect(nos.filter(\.cabecalho).count == 1)
    }

    // MARK: - Sheets (B8)

    @Test("Fechar das sheets de Alertas e Compartilhar tem alvo de pelo menos 44 × 44 pt (B8)", arguments: ["alertas", "compartilhar"])
    func fecharDaSheet(_ sheet: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let conteudo: AnyView = sheet == "alertas"
            ? AnyView(AlertasView(pessoaID: "cam-1001") {})
            : AnyView(CompartilharPerfilView(pessoaID: "cam-1001") {})
        window.rootViewController = UIHostingController(rootView: conteudo)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let id = "\(sheet)_fechar"
        var elemento: NSObject?
        let limite = ContinuousClock.now + .seconds(10)
        while elemento == nil, ContinuousClock.now < limite {
            window.layoutIfNeeded()
            elemento = elementoAcessivel(id: id, em: window)
            if elemento == nil { try await Task.sleep(for: .milliseconds(50)) }
        }
        let fechar = try #require(elemento)
        #expect(fechar.accessibilityTraits.contains(.button))
        #expect(fechar.accessibilityFrame.width >= 44, "largura \(fechar.accessibilityFrame)")
        #expect(fechar.accessibilityFrame.height >= 44, "altura \(fechar.accessibilityFrame)")
    }

    /// Elemento de acessibilidade com o id (para ativar como o VoiceOver).
    private func elementoAcessivel(id: String, em window: UIWindow) -> NSObject? {
        var achado: NSObject?
        var visitados = Set<ObjectIdentifier>()
        func visitar(_ objeto: NSObject) {
            guard achado == nil, visitados.insert(ObjectIdentifier(objeto)).inserted else { return }
            if objeto.isAccessibilityElement {
                if Self.identificador(objeto) == id { achado = objeto }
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
            if let view = objeto as? UIView { view.subviews.forEach(visitar) }
        }
        visitar(window)
        return achado
    }
}
