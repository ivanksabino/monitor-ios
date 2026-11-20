import Foundation
import Observation

/// Estado de uma lista paginada (espelho do `PageState<Item>` do Android).
public struct PageState<Item: Identifiable & Sendable>: Sendable where Item.ID: Sendable {
    /// Situação do fim da lista (vira o `ListFooterState` na tela).
    public enum Status: Sendable, Hashable {
        /// Pronta para pedir a próxima página.
        case ocioso
        /// Pedindo uma página (a primeira, a próxima ou o refresh).
        case carregando
        /// A última tentativa falhou; `retry()` repete exatamente ela.
        case erro(AppError)
        /// Não há mais páginas.
        case fim
    }

    public var itens: [Item]
    public var status: Status
    /// Os itens vieram do aparelho e a rede ainda não confirmou (ou falhou: "Mostrando dados salvos").
    public var deCache: Bool
    /// Pull-to-refresh em andamento.
    public var atualizando: Bool

    public init(itens: [Item] = [], status: Status = .ocioso, deCache: Bool = false, atualizando: Bool = false) {
        self.itens = itens
        self.status = status
        self.deCache = deCache
        self.atualizando = atualizando
    }

    public var carregando: Bool { status == .carregando }
    public var noFim: Bool { status == .fim }
    public var erro: AppError? {
        if case .erro(let erro) = status { erro } else { nil }
    }
}

extension PageState: Equatable where Item: Equatable {}

/// Contrato do `Paginator<Item>` (implementado no módulo Data), para as features receberem pela factory
/// sem conhecer o Data. Mesmo contrato no Android.
@MainActor
public protocol ListaPaginada<Item>: AnyObject, Observable {
    associatedtype Item: Identifiable & Sendable where Item.ID: Sendable

    var state: PageState<Item> { get }
    /// Primeira carga: mostra o salvo no aparelho e revalida a primeira página na rede. Idempotente.
    func loadFirst() async
    /// Pede a próxima página quando `atual` está a menos de `limiar` itens do fim.
    func loadNextIfNeeded(atual: Item.ID) async
    /// Pull-to-refresh: primeira página direto da rede, substituindo a lista.
    func refresh() async
    /// Repete a última operação que falhou.
    func retry() async
}
