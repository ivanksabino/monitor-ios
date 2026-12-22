import DesignSystem
import Domain
import Testing
@testable import FeaturePerfil

@MainActor
@Suite("Rodapé da lista de posts do Perfil")
struct PerfilRodapeTests {
    @Test("Erro da primeira página não fala em \"mais posts\"")
    func erroPrimeiraPagina() {
        let textos = PerfilView.rodapeTextos(.erro(.semConexao, primeiraPagina: true))
        #expect(textos.erro == "Não foi possível carregar os posts.")
    }

    @Test("Erro de página seguinte e demais situações usam os textos padrão")
    func demais() {
        #expect(PerfilView.rodapeTextos(.erro(.semConexao, primeiraPagina: false)).erro == "Não foi possível carregar mais posts.")
        #expect(PerfilView.rodapeTextos(.fim) == .posts)
        #expect(PerfilView.rodapeTextos(.carregandoMais) == .posts)
    }
}
