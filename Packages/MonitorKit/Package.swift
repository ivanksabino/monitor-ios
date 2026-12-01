// swift-tools-version: 6.0
//
// MonitorKit: todo o código do app fora da casca (App/).
// As regras de dependência da arquitetura (contracts/arquitetura.md §2) estão
// expressas nas dependências de cada target abaixo:
//
//   App ──▶ Feature* ──▶ Domain, DesignSystem, Routing, Analytics, FeatureFlags
//   App ──▶ Data ──▶ Domain, APIClient, Database
//   APIClient ──▶ Network (reexportado: `NetworkError`/`Endpoint` chegam ao Data pelo APIClient)
//   DesignSystem ──▶ ImageLoader
//   Network, ImageLoader, Storage, Database ──▶ (nada do domínio)
//
// Feature nunca importa outra feature nem Data. Só o App conhece implementações concretas.
// Analytics e FeatureFlags nas features: só as fachadas/protocolos (`Analytics`, `FeatureFlags`);
// os sinks e provedores concretos são escolhidos no App (decisão de 2026-11-18, registrada no README).

import PackageDescription

// MARK: - Grupos de dependência (uma linha por regra da arquitetura)

let featureDependencies: [Target.Dependency] = ["Domain", "DesignSystem", "Routing", "Analytics", "FeatureFlags"]

// MARK: - Targets

let package = Package(
    name: "MonitorKit",
    defaultLocalization: "pt-BR",
    platforms: [.iOS(.v18)],
    products: [
        // Estáticos de propósito: o target `Network` tem o mesmo nome do Network.framework da Apple.
        // Se virar framework dinâmico (o Xcode promove sozinho quando dois targets linkam o mesmo produto),
        // o nosso `Network.framework` encobre o do sistema e o app quebra ao carregar (dyld).
        // O App/project.yml tem uma fase de build que falha se isso acontecer.
        .library(
            name: "MonitorKit",
            type: .static,
            targets: [
                "Routing", "DesignSystem", "Network", "ImageLoader", "Storage", "Database",
                "Analytics", "FeatureFlags", "APIClient", "Domain", "Data",
                "FeatureFeed", "FeatureExplorar", "FeaturePerfil", "FeatureEntenda",
                "FeatureParticipe", "FeatureAjustes",
            ]
        ),
        .library(name: "TestSupport", type: .static, targets: ["TestSupport"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", "7.0.0"..<"8.0.0"),
    ],
    targets: [
        // Core sem domínio
        .target(name: "Network"),
        .target(name: "ImageLoader", dependencies: ["Network"]),
        .target(name: "Storage"),
        .target(name: "Database", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "Analytics"),
        .target(name: "FeatureFlags"),

        // Domínio e dados
        .target(name: "Domain"),
        .target(name: "APIClient", dependencies: ["Network"]),
        .target(name: "Data", dependencies: ["Domain", "APIClient", "Database"]),

        // UI compartilhada e navegação
        // Fontes (OFL) e String Catalog do DS vão no bundle de recursos do target.
        .target(name: "DesignSystem", dependencies: ["ImageLoader"], resources: [.process("Resources")]),
        .target(name: "Routing", dependencies: ["Domain"]),

        // Features (nunca dependem umas das outras nem de Data)
        // Cada feature tem o próprio String Catalog (pt-BR) em `Resources/`.
        .target(name: "FeatureFeed", dependencies: featureDependencies, resources: [.process("Resources")]),
        .target(name: "FeatureExplorar", dependencies: featureDependencies, resources: [.process("Resources")]),
        .target(name: "FeaturePerfil", dependencies: featureDependencies, resources: [.process("Resources")]),
        .target(name: "FeatureEntenda", dependencies: featureDependencies, resources: [.process("Resources")]),
        .target(name: "FeatureParticipe", dependencies: featureDependencies, resources: [.process("Resources")]),
        .target(name: "FeatureAjustes", dependencies: featureDependencies, resources: [.process("Resources")]),

        // Apoio a testes (stubs, dublês e acesso às fixtures do contrato)
        .target(
            name: "TestSupport",
            dependencies: ["Network", "Analytics", "Domain"]
        ),

        // Testes por módulo
        .testTarget(name: "NetworkTests", dependencies: ["Network", "TestSupport"], resources: [.copy("Certificados")]),
        .testTarget(name: "StorageTests", dependencies: ["Storage", "TestSupport"]),
        .testTarget(name: "DatabaseTests", dependencies: ["Database"]),
        .testTarget(name: "AnalyticsTests", dependencies: ["Analytics", "TestSupport"]),
        .testTarget(name: "FeatureFlagsTests", dependencies: ["FeatureFlags", "TestSupport"]),
        .testTarget(name: "RoutingTests", dependencies: ["Routing", "Domain"]),
        .testTarget(name: "APIClientTests", dependencies: ["APIClient", "Network", "TestSupport"]),
        .testTarget(name: "DomainTests", dependencies: ["Domain"]),
        .testTarget(name: "DataTests", dependencies: ["Data", "Domain", "APIClient", "Database", "TestSupport"]),
        .testTarget(name: "ImageLoaderTests", dependencies: ["ImageLoader", "Network", "TestSupport"]),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem", "TestSupport"]),
        .testTarget(
            name: "FeaturePerfilTests",
            dependencies: ["FeaturePerfil", "Domain", "DesignSystem", "Routing", "Analytics", "FeatureFlags", "TestSupport"]
        ),
        .testTarget(
            name: "FeatureExplorarTests",
            dependencies: ["FeatureExplorar", "Domain", "DesignSystem", "Routing", "Analytics", "TestSupport"]
        ),
        .testTarget(
            name: "FeatureEntendaTests",
            dependencies: ["FeatureEntenda", "Domain", "DesignSystem", "Routing", "Analytics", "TestSupport"]
        ),
        .testTarget(
            name: "FeatureFeedTests",
            dependencies: ["FeatureFeed", "Domain", "DesignSystem", "Routing", "Analytics", "TestSupport"]
        ),
        .testTarget(
            name: "FeatureAjustesTests",
            dependencies: ["FeatureAjustes", "Domain", "DesignSystem", "Routing", "Analytics", "TestSupport"]
        ),
        .testTarget(
            name: "FeatureParticipeTests",
            dependencies: ["FeatureParticipe", "Analytics", "TestSupport"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
