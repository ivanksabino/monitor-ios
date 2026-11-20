import Foundation
import Synchronization

/// Flags conhecidas pelo app, cada uma com o valor padrão usado quando nenhum provedor decide.
public enum FeatureFlag: String, Sendable, Hashable, CaseIterable {
    /// Link "Ver explicação" nos posts.
    case explicacaoDoPost = "explicacao_do_post"
    /// Botão Alertas no Perfil.
    case alertas
    /// Segmento "Em números" no Perfil.
    case perfilEmNumeros = "perfil_em_numeros"
    /// Seção Dinheiro do Perfil (`telas/02-dinheiro.md`). Desligada = chip Dinheiro em "Em breve".
    /// Chave literal do contrato (D-31): `-ff_mostraDinheiro NO`.
    case mostraDinheiro

    public var defaultValue: Bool {
        switch self {
        case .explicacaoDoPost, .alertas, .perfilEmNumeros, .mostraDinheiro: true
        }
    }
}

/// Consulta de flags. As features recebem esta interface pela factory.
public protocol FeatureFlags: Sendable {
    func isEnabled(_ flag: FeatureFlag) -> Bool
}

/// Provedor local: valores padrão do catálogo, com sobrescritas (menu de debug, testes, argumentos de launch).
public final class LocalFeatureFlags: FeatureFlags {
    private let overrides: Mutex<[FeatureFlag: Bool]>

    public init(overrides: [FeatureFlag: Bool] = [:]) {
        self.overrides = Mutex(overrides)
    }

    public func isEnabled(_ flag: FeatureFlag) -> Bool {
        overrides.withLock { $0[flag] } ?? flag.defaultValue
    }

    public func set(_ flag: FeatureFlag, enabled: Bool?) {
        overrides.withLock { $0[flag] = enabled }
    }

    /// Lê sobrescritas de argumentos de launch no formato `-ff_<flag> YES|NO` (UI tests, Trail).
    public static func overrides(fromLaunchArguments arguments: [String]) -> [FeatureFlag: Bool] {
        var result: [FeatureFlag: Bool] = [:]
        for (index, argument) in arguments.enumerated() where argument.hasPrefix("-ff_") {
            guard let flag = FeatureFlag(rawValue: String(argument.dropFirst(4))),
                  arguments.indices.contains(index + 1)
            else { continue }
            switch arguments[index + 1].uppercased() {
            case "YES", "TRUE", "1": result[flag] = true
            case "NO", "FALSE", "0": result[flag] = false
            default: continue
            }
        }
        return result
    }
}
