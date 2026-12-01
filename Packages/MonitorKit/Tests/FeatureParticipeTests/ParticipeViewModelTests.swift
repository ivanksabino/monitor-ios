import Analytics
@testable import FeatureParticipe
import Foundation
import Testing
import TestSupport

@MainActor
@Suite("ParticipeViewModel")
struct ParticipeViewModelTests {
    @Test("Aparecer registra tela_vista(participe) e não abre nada")
    func apareceu() async {
        let analytics = SpyAnalyticsSink()
        let vm = ParticipeViewModel(analytics: Analytics(sinks: [analytics]))
        await vm.send(.apareceu)
        #expect(analytics.events == [.telaVista(.participe)])
        #expect(vm.efeitos.isEmpty)
    }

    @Test("Cada link vira o efeito de abrir no navegador com a URL oficial e registra abriu_link_externo(destino)", arguments: [
        (LinkParticipe.camara, "https://www.camara.leg.br/", "camara_enquete"),
        (LinkParticipe.senado, "https://www12.senado.leg.br/ecidadania", "senado_ecidadania"),
    ])
    func link(link: LinkParticipe, url: String, destino: String) async {
        let analytics = SpyAnalyticsSink()
        let vm = ParticipeViewModel(analytics: Analytics(sinks: [analytics]))
        await vm.send(.tocouLink(link))
        #expect(vm.efeitos == [.abrirNoNavegador(URL(string: url)!)])
        #expect(analytics.events == [.abriuLinkExterno(pessoaID: nil, destino: destino)])
        #expect(analytics.events.first?.parameters == ["destino": destino])
        // A View consome a fila uma vez.
        #expect(vm.consumirEfeitos() == [.abrirNoNavegador(URL(string: url)!)])
        #expect(vm.efeitos.isEmpty)
    }

    @Test("Nome do link (D-33): texto visível primeiro, 'Abre fora do app' no fim")
    func nomes() {
        #expect(ParticipeTextos.nome(.camara) == "Opinar na enquete oficial da Câmara. Cada projeto tem a sua, no site da Câmara. Abre fora do app")
        #expect(ParticipeTextos.nome(.senado) == "Propor uma ideia de lei. No e-Cidadania do Senado; com 20 mil apoios, vira sugestão. Abre fora do app")
        #expect(ParticipeTextos.nome(.camara).hasPrefix(ParticipeTextos.titulo(.camara)))
    }
}
