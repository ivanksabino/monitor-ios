import Foundation
import Network

/// Acesso às fixtures do contrato (`contracts/fixtures`) direto da pasta compartilhada com o Android,
/// sem cópia: os testes rodam no simulador, que enxerga o disco do Mac.
///
/// A pasta pode ser sobrescrita pela variável de ambiente `MONITOR_CONTRACTS_DIR` (aponta para `contracts/`).
public enum ContractFixtures {
    public static var directory: URL {
        if let override = ProcessInfo.processInfo.environment["MONITOR_CONTRACTS_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override).appending(path: "fixtures", directoryHint: .isDirectory)
        }
        // .../ios/Packages/MonitorKit/Sources/TestSupport/ContractFixtures.swift → .../contracts/fixtures
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        return url.appending(path: "contracts/fixtures", directoryHint: .isDirectory)
    }

    public static func data(named name: String) throws -> Data {
        try Data(contentsOf: directory.appending(path: name))
    }

    #if DEBUG
    public static var store: FixtureStore { FixtureStore(directory: directory) }
    #endif
}
