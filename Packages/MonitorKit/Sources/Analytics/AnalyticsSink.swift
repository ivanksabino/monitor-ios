import Foundation
import os

/// Destino de eventos. O app injeta o SDK real como um sink; as features só conhecem `Analytics`.
public protocol AnalyticsSink: Sendable {
    func track(_ event: AnalyticsEvent)
}

/// Fachada única de analytics: repassa cada evento a todos os sinks.
public struct Analytics: Sendable {
    private let sinks: [any AnalyticsSink]

    public init(sinks: [any AnalyticsSink]) {
        self.sinks = sinks
    }

    /// Analytics que descarta tudo (previews).
    public static let disabled = Analytics(sinks: [])

    public func track(_ event: AnalyticsEvent) {
        for sink in sinks { sink.track(event) }
    }
}

/// Sink que escreve os eventos no log do sistema (Debug e diagnóstico).
public struct LogAnalyticsSink: AnalyticsSink {
    private let logger: Logger

    public init(logger: Logger = Logger(subsystem: "dev.monitorcidadao.app", category: "Analytics")) {
        self.logger = logger
    }

    public func track(_ event: AnalyticsEvent) {
        logger.info("\(Self.format(event), privacy: .public)")
    }

    /// `nome {chave=valor, ...}` com chaves em ordem alfabética.
    public static func format(_ event: AnalyticsEvent) -> String {
        let parameters = event.parameters
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")
        return parameters.isEmpty ? event.name : "\(event.name) {\(parameters)}"
    }
}
