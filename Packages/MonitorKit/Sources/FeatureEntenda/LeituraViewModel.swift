import DesignSystem
import Domain
import Foundation
import Observation

/// Página de leitura "Para saber mais" (`GET /v1/entenda/leituras/{id}`), em mão única (`state` + `send(action)`).
/// Mesmo cache de 7 dias do Entenda (tabela `conteudo`, chave = rota da leitura).
@MainActor @Observable
public final class LeituraViewModel {
    public enum Status: Sendable, Equatable {
        case carregando
        case conteudo
        case erro(AppError)
    }

    public struct State: Equatable {
        public var leitura: Leitura?
        public var status: Status = .carregando
        public var doCache = false
        /// Leitura salva na tela e a rede falhou: aviso "Mostrando dados salvos".
        public var mostrandoDadosSalvos = false

        public init() {}
    }

    public enum Action: Sendable, Equatable {
        case apareceu
        case puxouParaAtualizar
        case tocouTentarDeNovo
    }

    public let id: String
    public private(set) var state = State()

    @ObservationIgnored private let repository: any EntendaRepository
    @ObservationIgnored private let announcer: any A11yAnnouncing
    @ObservationIgnored private var cargaConcluida = false
    @ObservationIgnored private var geracao = 0

    public init(id: String, repository: any EntendaRepository, announcer: any A11yAnnouncing) {
        self.id = id
        self.repository = repository
        self.announcer = announcer
    }

    public func send(_ action: Action) async {
        switch action {
        case .apareceu:
            guard !cargaConcluida else { return }
            await carregar(politica: .padrao)
            if !Task.isCancelled { cargaConcluida = true }
        case .puxouParaAtualizar:
            await carregar(politica: .ignorarCache)
        case .tocouTentarDeNovo:
            await carregar(politica: .padrao)
        }
    }

    private func carregar(politica: PoliticaRede) async {
        geracao += 1
        let minhaGeracao = geracao

        if state.leitura == nil {
            state.status = .carregando
            if let salva = await repository.leituraSalva(id), minhaGeracao == geracao {
                state.leitura = salva
                state.doCache = true
                state.status = .conteudo
            }
        }
        guard minhaGeracao == geracao else { return }

        do {
            let nova = try await repository.buscarLeitura(id, politica: politica)
            guard minhaGeracao == geracao else { return }
            state.leitura = nova
            state.doCache = false
            state.mostrandoDadosSalvos = false
            state.status = .conteudo
        } catch {
            guard minhaGeracao == geracao, let erro = AppError.from(error) else { return }
            if state.leitura != nil {
                state.mostrandoDadosSalvos = state.doCache
            } else {
                state.status = .erro(erro)
                announcer.announce(Self.mensagemDeErro(erro))
            }
        }
    }

    /// Id inexistente (`404`) não oferece "Tentar de novo"; as outras falhas, sim.
    static func mensagemDeErro(_ erro: AppError) -> String {
        erro == .naoEncontrado ? L10n.tr("leitura.nao_encontrada") : L10n.tr("leitura.erro")
    }
}
