import SwiftUI

/// Anúncio para o leitor de tela (a11y-nativo §10). Anúncio é **transição de estado**, não render:
/// chame só quando algo mudou sem o foco ir até lá (ex.: "Não foi possível seguir Ana Ribeiro. Tente de novo.").
/// Se o foco já vai para o conteúdo novo, não anuncie (fala duplicada).
///
/// Único ponto do app que fala com `AccessibilityNotification`: ViewModels recebem um `A11yAnnouncing`
/// pela factory (teste usa um espião), views pegam do ambiente (`@Environment(\.a11yAnnouncer)`).
public protocol A11yAnnouncing: Sendable {
    @MainActor func announce(_ message: String)
}

/// Implementação do sistema: `AccessibilityNotification.Announcement` com prioridade alta
/// (não é cortado por outra fala do VoiceOver). Sem leitor ativo, o sistema ignora.
public struct A11yAnnouncer: A11yAnnouncing {
    private let post: @MainActor @Sendable (AttributedString) -> Void

    public init() {
        self.init { AccessibilityNotification.Announcement($0).post() }
    }

    /// - Parameter post: destino do anúncio (testes injetam um espião).
    public init(post: @escaping @MainActor @Sendable (AttributedString) -> Void) {
        self.post = post
    }

    @MainActor
    public func announce(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        post(Self.attributed(trimmed))
    }

    /// Texto do anúncio com prioridade alta de fala.
    static func attributed(_ message: String) -> AttributedString {
        var text = AttributedString(message)
        text.accessibilitySpeechAnnouncementPriority = .high
        return text
    }
}

extension EnvironmentValues {
    /// Anunciador do app. O padrão fala com o sistema; previews e testes podem trocar.
    @Entry public var a11yAnnouncer: any A11yAnnouncing = A11yAnnouncer()
}
