import Foundation
import Observation

/// Situação de uma lista paginada (mesmo modelo do `StatusPagina` do Android, D-05).
public enum StatusPagina: Sendable, Hashable {
    /// Pronta para pedir a próxima página.
    case ocioso
    /// Primeira carga sem nada para mostrar (esqueleto / rodapé carregando).
    case carregandoPrimeira
    /// Rodapé "Carregando mais posts".
    case carregandoMais
    /// Falhou; `primeiraPagina` diz se é o erro da primeira página (lista vazia) ou o do rodapé.
    /// `retry()` repete exatamente a carga que falhou.
    case erro(AppError, primeiraPagina: Bool)
    /// Não há mais páginas.
    case fim
}

/// Estado de uma lista paginada (espelho do `PageState<Item>` do Android).
public struct PageState<Item: Identifiable & Sendable>: Sendable where Item.ID: Sendable {
    public var itens: [Item]
    public var status: StatusPagina
    /// Os itens vieram do aparelho e a rede ainda não confirmou (ou falhou: "Mostrando dados salvos").
    public var doCache: Bool
    /// Pull-to-refresh em andamento, com os itens atuais ainda na tela.
    public var atualizando: Bool
    /// A revalidação (ou o pull-to-refresh) falhou, mas há itens na tela: aviso discreto, **não** vai para o
    /// rodapé da lista.
    public var erroRevalidacao: AppError?

    public init(
        itens: [Item] = [],
        status: StatusPagina = .ocioso,
        doCache: Bool = false,
        atualizando: Bool = false,
        erroRevalidacao: AppError? = nil
    ) {
        self.itens = itens
        self.status = status
        self.doCache = doCache
        self.atualizando = atualizando
        self.erroRevalidacao = erroRevalidacao
    }

    public var fim: Bool { status == .fim }

    /// Erro de carga (primeira página ou rodapé). O erro de revalidação fica em `erroRevalidacao`.
    public var erro: AppError? {
        if case .erro(let erro, _) = status { erro } else { nil }
    }
}

extension PageState: Equatable where Item: Equatable {}

/// Lista paginada por cursor (arquitetura §6). O contrato mora no Domain para a feature recebê-lo pela
/// factory sem conhecer o Data; a implementação (`CursorPaginator`) fica no Data. Mesmo contrato no Android.
@MainActor
public protocol Paginator<Item>: AnyObject, Observable {
    associatedtype Item: Identifiable & Sendable where Item.ID: Sendable

    var state: PageState<Item> { get }
    /// Primeira carga: mostra o salvo no aparelho e revalida a primeira página na rede. Idempotente.
    func loadFirst() async
    /// Pede a próxima página quando o item `atual` (pelo id) está a `limiar` itens do fim, ou menos.
    /// Pedido feito durante outra carga fica guardado e é reavaliado quando ela termina (D-06).
    func loadNextIfNeeded(atual: Item.ID) async
    /// Pull-to-refresh: primeira página direto da rede, substituindo a lista.
    func refresh() async
    /// Repete a carga que falhou (primeira página, próxima página ou revalidação).
    func retry() async
}
