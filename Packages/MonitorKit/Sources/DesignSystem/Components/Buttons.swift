import SwiftUI

// MARK: - Estilo base

/// Aparência dos botões de ação do DS. Altura mínima de 44 pt (a11y-nativo §12), texto que quebra linha
/// em Dynamic Type grande (sem `lineLimit`), ícone decorativo (o nome vem do texto).
public struct DSButtonStyle: ButtonStyle {
    public enum Kind: Sendable {
        /// Ação principal: fundo `accent`, texto `accent/on`.
        case primary
        /// Ação secundária: fundo `bg/canvas`, texto `text/ink`.
        case secondary
    }

    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    public init(_ kind: Kind) {
        self.kind = kind
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(.label)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.ds(foreground))
            .padding(.horizontal, DSSpace.lg)
            .padding(.vertical, DSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: DSTouch.minimum)
            .background(Color.ds(background), in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }

    private var foreground: ColorToken { kind == .primary ? DSColor.accentOn : DSColor.textInk }
    private var background: ColorToken { kind == .primary ? DSColor.accent : DSColor.bgCanvas }
}

/// Conteúdo de botão: texto + ícone SF Symbol opcional, decorativo.
struct ButtonLabel: View {
    let title: String
    let systemImage: String?

    var body: some View {
        HStack(spacing: DSSpace.sm) {
            if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Botões

/// Botão de ação principal (ex.: "Tentar de novo" em tela de erro).
public struct PrimaryButton: View {
    private let title: String
    private let systemImage: String?
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) { ButtonLabel(title: title, systemImage: systemImage) }
            .buttonStyle(DSButtonStyle(.primary))
    }
}

/// Botão de ação secundária (ex.: "Alertas" com sino).
public struct SecondaryButton: View {
    private let title: String
    private let systemImage: String?
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) { ButtonLabel(title: title, systemImage: systemImage) }
            .buttonStyle(DSButtonStyle(.secondary))
    }
}

// MARK: - Toggle (Seguir)

/// Textos de um `ToggleButton`. O **nome acessível é fixo**; o estado vai no valor (a11y-nativo §6).
public struct ToggleButtonModel: Sendable, Equatable {
    /// Texto visível desligado ("Seguir").
    public let title: String
    /// Texto visível ligado ("Seguindo").
    public let activeTitle: String
    /// Nome acessível fixo, igual nos dois estados ("Seguir Ana Ribeiro"). Começa pelo texto visível (WCAG 2.5.3).
    public let accessibilityLabel: String
    /// Estado falado ligado ("seguindo").
    public let activeValue: String
    /// Estado falado desligado ("não seguindo").
    public let inactiveValue: String

    public init(title: String, activeTitle: String, accessibilityLabel: String, activeValue: String, inactiveValue: String) {
        self.title = title
        self.activeTitle = activeTitle
        self.accessibilityLabel = accessibilityLabel
        self.activeValue = activeValue
        self.inactiveValue = inactiveValue
    }

    /// Botão Seguir de uma pessoa: "Seguir" ↔ "Seguindo", nome "Seguir <nome>", estado "seguindo"/"não seguindo".
    public static func seguir(nome: String) -> ToggleButtonModel {
        ToggleButtonModel(
            title: L10n.tr("seguir.titulo"),
            activeTitle: L10n.tr("seguir.titulo.ativo"),
            accessibilityLabel: L10n.tr("seguir.label \(nome)"),
            activeValue: L10n.tr("seguir.estado.ativo"),
            inactiveValue: L10n.tr("seguir.estado.inativo")
        )
    }

    public func visibleTitle(isOn: Bool) -> String { isOn ? activeTitle : title }
    public func accessibilityValue(isOn: Bool) -> String { isOn ? activeValue : inactiveValue }

    /// Comandos de Controle por Voz (WCAG 2.5.3): o nome fixo e o texto visível do estado atual,
    /// para que "Tocar Seguindo" também ache o botão ligado.
    public func inputLabels(isOn: Bool) -> [String] {
        let visible = visibleTitle(isOn: isOn)
        return visible == accessibilityLabel ? [accessibilityLabel] : [accessibilityLabel, visible]
    }
}

/// Botão de liga/desliga (Seguir). Desligado = primário; ligado = secundário com check.
/// Trait `.isToggle`; o label não muda com o estado e o foco fica no botão (sem anúncio ao tocar).
public struct ToggleButton: View {
    private let model: ToggleButtonModel
    private let isOn: Bool
    private let action: () -> Void

    public init(_ model: ToggleButtonModel, isOn: Bool, action: @escaping () -> Void) {
        self.model = model
        self.isOn = isOn
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ButtonLabel(title: model.visibleTitle(isOn: isOn), systemImage: isOn ? "checkmark" : nil)
        }
        .buttonStyle(DSButtonStyle(isOn ? .secondary : .primary))
        .accessibilityLabel(Text(verbatim: model.accessibilityLabel))
        .accessibilityValue(Text(verbatim: model.accessibilityValue(isOn: isOn)))
        .accessibilityInputLabels(model.inputLabels(isOn: isOn).map { Text(verbatim: $0) })
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Ícone circular

/// Botão só com ícone, circular, 44×44 (ex.: Voltar e Compartilhar sobre a capa).
/// O nome acessível é **obrigatório** (a11y-nativo §7). O ícone escala com Dynamic Type até caber no círculo
/// de 44 pt (que fica fixo sobre a capa); além disso, tocar e segurar mostra o Visualizador de Conteúdo Grande.
public struct CircleIconButton: View {
    private let systemImage: String
    private let accessibilityLabel: String
    private let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 18

    public init(systemImage: String, accessibilityLabel: String, action: @escaping () -> Void) {
        assert(!accessibilityLabel.isEmpty, "CircleIconButton precisa de nome acessível")
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: min(iconSize, Self.maxIconSize), weight: .semibold))
                .foregroundStyle(Color.ds(DSColor.textInk))
                .frame(width: DSTouch.minimum, height: DSTouch.minimum)
                .background(Color.ds(DSColor.bgSurface).opacity(0.94), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityShowsLargeContentViewer {
            Label { Text(verbatim: accessibilityLabel) } icon: { Image(systemName: systemImage) }
        }
    }

    /// Maior ícone que ainda respira dentro do círculo de 44 pt.
    static let maxIconSize: CGFloat = 26
}

#Preview("Botões") {
    struct Demo: View {
        @State var seguindo = false
        var body: some View {
            VStack(spacing: DSSpace.md) {
                HStack(spacing: DSSpace.sm) {
                    ToggleButton(.seguir(nome: "Ana Ribeiro"), isOn: seguindo) { seguindo.toggle() }
                    SecondaryButton("Alertas", systemImage: "bell") {}
                }
                PrimaryButton("Tentar de novo") {}
                PrimaryButton("Desabilitado") {}.disabled(true)
                HStack {
                    CircleIconButton(systemImage: "arrow.left", accessibilityLabel: "Voltar") {}
                    Spacer()
                    CircleIconButton(systemImage: "square.and.arrow.up", accessibilityLabel: "Compartilhar perfil") {}
                }
                .padding()
                .background(Color.ds(DSColor.accent))
            }
            .padding()
            .background(Color.ds(DSColor.bgSurface))
        }
    }
    return Demo()
}
