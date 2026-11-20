@testable import DesignSystem
import Foundation
import SwiftUI
import Testing

@Suite("Nomes e estados acessíveis dos componentes (a11y-nativo)")
struct ComponentesA11yTests {
    // MARK: - Seguir

    @Test("Seguir: nome fixo nos dois estados, estado no valor, texto visível muda")
    func seguir() {
        let model = ToggleButtonModel.seguir(nome: "Ana Ribeiro")
        #expect(model.accessibilityLabel == "Seguir Ana Ribeiro")
        #expect(model.visibleTitle(isOn: false) == "Seguir")
        #expect(model.visibleTitle(isOn: true) == "Seguindo")
        #expect(model.accessibilityValue(isOn: false) == "não seguindo")
        #expect(model.accessibilityValue(isOn: true) == "seguindo")
        // WCAG 2.5.3: o nome começa pelo texto visível do estado inicial.
        #expect(model.accessibilityLabel.hasPrefix(model.visibleTitle(isOn: false)))
    }

    @Test("Seguir: Controle por Voz aceita o nome fixo e o texto visível do estado (WCAG 2.5.3)")
    func seguirInputLabels() {
        let model = ToggleButtonModel.seguir(nome: "Ana Ribeiro")
        #expect(model.inputLabels(isOn: false) == ["Seguir Ana Ribeiro", "Seguir"])
        #expect(model.inputLabels(isOn: true) == ["Seguir Ana Ribeiro", "Seguindo"])
        for isOn in [false, true] {
            #expect(model.inputLabels(isOn: isOn).contains(model.visibleTitle(isOn: isOn)))
        }
    }

    @Test("Chips de status com o mesmo texto convivem (sem id duplicado)")
    func chipsRepetidos() {
        let chips = [ChipModel("1º mandato"), ChipModel("1º mandato")]
        #expect(StatusChipsGroup.accessibilityLabel(for: chips) == "1º mandato, 1º mandato")
    }

    // MARK: - Agrupamentos

    @Test("Chips de status viram uma frase só, com pausas")
    func chipsDeStatus() {
        let chips = [ChipModel("Em exercício", tone: .accent), ChipModel("Mandato 2027–2031"), ChipModel("1º mandato")]
        #expect(StatusChipsGroup.accessibilityLabel(for: chips) == "Em exercício, Mandato 2027–2031, 1º mandato")
    }

    @Test("StatCard sem label explícito junta valor e legenda")
    func statCard() {
        #expect(StatCard.defaultAccessibilityLabel(value: "92%", caption: "de presença") == "92% de presença")
        #expect(StatCard.defaultAccessibilityLabel(value: "14", caption: "projetos apresentados") == "14 projetos apresentados")
    }

    // MARK: - Abas

    @Test("Troca de aba é idempotente: tocar na selecionada não muda nada")
    func abaIdempotente() {
        #expect(TabSelection.change(from: "resumo", to: "resumo") == nil)
        #expect(TabSelection.change(from: "resumo", to: "numeros") == "numeros")
    }

    @Test("Aba: botão sempre, selecionado só na ativa")
    func traitsDaAba() {
        #expect(TabOptionAccessibility.traits(isSelected: true) == [.isButton, .isSelected])
        #expect(TabOptionAccessibility.traits(isSelected: false) == .isButton)
    }

    // MARK: - Cabeçalhos

    @Test("Cada nível de título tem um estilo visual padrão coerente")
    func niveisDeTitulo() {
        #expect(SectionHeader.defaultStyle(for: .h1) == .title)
        #expect(SectionHeader.defaultStyle(for: .h2) == .headline)
        #expect(SectionHeader.defaultStyle(for: .h3) == .cardTitle)
        #expect(HeadingLevel.allCases.map(\.rawValue) == [1, 2, 3])
    }

    // MARK: - Layout que reflui

    @Test("Grade de 2 colunas vira 1 em tamanho de acessibilidade")
    func gradeReflui() {
        #expect(AdaptiveGrid<EmptyView>.columnCount(preferred: 2, for: .large) == 2)
        #expect(AdaptiveGrid<EmptyView>.columnCount(preferred: 2, for: .xxxLarge) == 2)
        #expect(AdaptiveGrid<EmptyView>.columnCount(preferred: 2, for: .accessibility1) == 1)
        #expect(AdaptiveGrid<EmptyView>.columnCount(preferred: 2, for: .accessibility5) == 1)
    }

    // MARK: - Movimento

    @Test("Esqueleto não anima com Reduzir movimento")
    func esqueletoRespeitaReduzirMovimento() {
        #expect(SkeletonView<EmptyView>.animates(reduceMotion: true) == false)
        #expect(SkeletonView<EmptyView>.animates(reduceMotion: false) == true)
    }

    // MARK: - Rodapé de lista

    @Test("Textos do rodapé da lista de posts")
    func rodape() {
        let texts = ListFooterTexts.posts
        #expect(texts.carregando == "Carregando mais posts")
        #expect(texts.tentarDeNovo == "Tentar de novo")
        #expect(texts.fim == "Você viu todos os posts")
        #expect(!texts.erro.isEmpty)
    }

    // MARK: - Anúncios

    @Test("Anunciador: fala o texto com prioridade alta e ignora mensagem vazia")
    @MainActor
    func anunciador() {
        let spy = AnnouncementSpy()
        let announcer = A11yAnnouncer { spy.posted.append($0) }

        announcer.announce("Não foi possível seguir Ana Ribeiro. Tente de novo.")
        announcer.announce("   ")
        announcer.announce("")

        #expect(spy.posted.count == 1)
        let posted = spy.posted[0]
        #expect(String(posted.characters) == "Não foi possível seguir Ana Ribeiro. Tente de novo.")
        #expect(posted.accessibilitySpeechAnnouncementPriority == .high)
    }
}

@MainActor
private final class AnnouncementSpy {
    var posted: [AttributedString] = []

    // MARK: - Voltar com gesto

    @Test("Gesto de voltar só começa com algo para voltar e sem transição em andamento")
    func gestoDeVoltar() {
        #expect(DelegadoDoGestoDeVoltar.podeComecar(telas: 2, emTransicao: false))
        #expect(!DelegadoDoGestoDeVoltar.podeComecar(telas: 1, emTransicao: false))
        #expect(!DelegadoDoGestoDeVoltar.podeComecar(telas: 3, emTransicao: true))
    }

    // MARK: - Seguir (reversão)

    @Test("Reversão de Seguir: mesma frase para o Perfil e para a fila")
    func reversaoSeguir() {
        #expect(FormatoSeguir.mensagemDeReversao(nome: "Ana Ribeiro", queriaSeguir: true) == "Não foi possível seguir Ana Ribeiro. Tente de novo.")
        #expect(FormatoSeguir.mensagemDeReversao(nome: "Ana Ribeiro", queriaSeguir: false) == "Não foi possível deixar de seguir Ana Ribeiro. Tente de novo.")
    }
}
