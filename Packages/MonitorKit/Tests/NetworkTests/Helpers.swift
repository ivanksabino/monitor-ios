import Foundation
@testable import Network
import Synchronization

/// Endpoint de teste com corpo simples.
struct Eco: Decodable, Sendable, Equatable {
    let valor: String
}

extension Endpoint where Response == Eco {
    static func eco(_ path: String = "/v1/eco", method: HTTPMethod = .get, cursor: String? = nil, priority: RequestPriority = .alta) -> Self {
        Endpoint(
            path: path,
            method: method,
            query: cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [],
            priority: priority
        )
    }
}

/// Contador seguro para closures `@Sendable`.
final class Counter: Sendable {
    private let value = Mutex(0)

    @discardableResult
    func increment() -> Int { value.withLock { $0 += 1; return $0 } }

    var count: Int { value.withLock { $0 } }
}

func ecoBody(_ valor: String) -> Data {
    Data(#"{"valor":"\#(valor)"}"#.utf8)
}

let baseURL = URL(string: "https://api.monitorcidadao.test")!
