import Analytics
import APIClient
import Data
import Database
import DesignSystem
import Domain
import FeatureFlags
import Foundation
import ImageLoader
import Network
import os
import Routing
import Storage

/// Raiz de composição: o único lugar que conhece implementações concretas.
/// Features recebem pelo `AppFactory` interfaces do Domain e as fachadas `Analytics` e `FeatureFlags`;
/// sinks e provedores concretos são escolhidos aqui.
@MainActor
final class AppContainer {
    /// Segurança de transporte do MVP: sem pinning, sem mTLS.
    /// Pinning e mTLS existem no módulo Network, mas **nada no app** passa outra configuração.
    static let transportSecurity = TransportSecurity.default

    let environment: APIEnvironment
    let httpClient: HTTPClient
    /// Imagens remotas (cache em disco e memória, downsampling). Mesma `TransportSecurity` da API.
    let imageLoader: ImageLoader
    let analytics: Analytics
    let featureFlags: LocalFeatureFlags
    let preferences: any Preferences
    let secrets: any SecretStore
    let database: AppDatabase
    /// Aba selecionada e um `Router` por aba (cada um com a sua pilha). O deep link entra por aqui.
    let navigation: AppNavigation
    /// Único ponto de anúncio ao leitor de tela (a11y-nativo §10).
    let announcer: any A11yAnnouncing

    // Dados (concretos só aqui; as features recebem os protocolos do Domain pela factory)
    let pessoaRepository: any PessoaRepository
    let postsRepository: any PostsRepository
    let dinheiroRepository: any DinheiroRepository
    /// Aba Explorar: bancada (cache na tabela `bancada`), busca (só rede) e a UF escolhida (`explorar_uf`).
    let bancadaRepository: any BancadaRepository
    let buscaRepository: any BuscaRepository
    let preferenciaDeUF: any PreferenciaDeUF
    /// Aba Entenda: conteúdo editorial com cache de 7 dias na tabela `conteudo` (chave = rota).
    let entendaRepository: any EntendaRepository
    let seguindoRepository: DefaultSeguindoRepository
    /// Importação inicial de `GET /v1/seguindo`, com status observável (o Início mostra carregando/erro).
    let importacaoDeSeguidos: DefaultImportacaoDeSeguidos
    let obterPerfil: ObterPerfil
    let seguirPessoa: SeguirPessoa
    /// Aba Você: escolhas do aparelho (observável; a raiz aplica o tema) e o "Apagar dados deste aparelho".
    let ajustes: AjustesNasPreferencias
    let apagarDados: ApagarDadosNoAparelho
    /// Versão e build reais do app (rodapé da aba Você).
    let versao: String
    let build: String
    #if DEBUG
    /// Fixtures desta sessão de rede (menu de debug pode ligar o modo falha por aqui). `nil` = rede real.
    private(set) var fixtures: FixtureSession?
    #endif

    static let logger = Logger(subsystem: "dev.monitorcidadao.app", category: "AppContainer")

    /// - Parameters:
    ///   - database: injetado nos testes (`.inMemory()`). `nil` abre o banco em disco do app.
    ///   - preferences: injetadas nos testes (`InMemoryPreferences`). `nil` usa o `UserDefaults` do app.
    init(
        environment: APIEnvironment = .padrao,
        launchArguments: [String] = ProcessInfo.processInfo.arguments,
        bundle: Bundle = .main,
        database: AppDatabase? = nil,
        preferences: (any Preferences)? = nil
    ) {
        #if DEBUG
        let apiBase = Self.apiBase(launchArguments: launchArguments)
        let environment = apiBase ?? environment
        #endif
        self.environment = environment
        self.preferences = preferences ?? UserDefaultsPreferences()
        secrets = KeychainSecretStore()

        #if DEBUG
        // Sobrescrita de flag por argumento de launch (UI tests, Trail) só existe em Debug, como as fixtures.
        featureFlags = LocalFeatureFlags(overrides: LocalFeatureFlags.overrides(fromLaunchArguments: launchArguments))
        analytics = Analytics(sinks: [LogAnalyticsSink()])
        // Com `-api_base`, as rotas vão para o backend informado: sem fixtures.
        let fixtureConfiguration = apiBase == nil
            ? Self.fixtureConfiguration(environment: environment, launchArguments: launchArguments, bundle: bundle)
            : nil
        var fixtures: FixtureSession?
        #else
        featureFlags = LocalFeatureFlags()
        analytics = Analytics(sinks: [])
        #endif

        let transport = URLSessionTransport(security: Self.transportSecurity) { configuration in
            #if DEBUG
            if let fixtureConfiguration {
                fixtures = FixtureURLProtocol.register(fixtureConfiguration, in: configuration)
            }
            #endif
        }
        #if DEBUG
        self.fixtures = fixtures
        #endif
        httpClient = HTTPClient(
            baseURL: environment.baseURL,
            transport: transport,
            interceptors: [
                HeadersInterceptor.padrao(appVersion: Self.appVersion(bundle)),
                AuthInterceptor(store: SecretTokenStore(secrets: secrets)),
                RetryInterceptor(),
                LoggingInterceptor(),
            ]
        )

        imageLoader = ImageLoader(transport: ImageLoader.makeTransport(security: Self.transportSecurity))

        let database = database ?? Self.openDatabase()
        self.database = database
        navigation = AppNavigation()
        announcer = A11yAnnouncer()

        let pessoaRepository = DefaultPessoaRepository(client: httpClient, database: database)
        self.pessoaRepository = pessoaRepository
        postsRepository = DefaultPostsRepository(client: httpClient, database: database)
        dinheiroRepository = DefaultDinheiroRepository(client: httpClient, database: database)
        bancadaRepository = DefaultBancadaRepository(client: httpClient, database: database)
        buscaRepository = DefaultBuscaRepository(client: httpClient)
        preferenciaDeUF = UFNasPreferencias(preferences: self.preferences)
        entendaRepository = DefaultEntendaRepository(client: httpClient, database: database)
        let seguindoRepository = DefaultSeguindoRepository(client: httpClient, database: database)
        self.seguindoRepository = seguindoRepository
        importacaoDeSeguidos = DefaultImportacaoDeSeguidos(repository: seguindoRepository)
        obterPerfil = ObterPerfil(repository: pessoaRepository)
        seguirPessoa = SeguirPessoa(repository: seguindoRepository)

        let ajustes = AjustesNasPreferencias(preferences: self.preferences)
        self.ajustes = ajustes
        apagarDados = ApagarDadosNoAparelho(
            database: database,
            imageLoader: imageLoader,
            preferences: self.preferences,
            ajustes: ajustes,
            urlCache: transport.session.configuration.urlCache
        )
        versao = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Router de cada aba.
    var routers: [Routing.Tab: Router] { navigation.routers }

    /// Lista paginada dos posts de uma pessoa (cache em `feed_pagina` + rede). Uma por tela de Perfil.
    func makePaginatorPosts(_ pessoa: Pessoa.ID) -> CursorPaginator<Post> {
        CursorPaginator(source: .posts(de: pessoa, repository: postsRepository))
    }

    /// Lista completa da bancada de uma UF numa casa (cache na tabela `bancada` + rede). Uma por tela "Bancada".
    func makePaginatorBancada(uf: String, casa: Casa) -> CursorPaginator<PessoaComPresenca> {
        CursorPaginator(source: .bancada(uf: uf, casa: casa, repository: bancadaRepository))
    }

    /// Tarefas de abertura do app: traz os seguidos iniciais (uma vez só) e reenvia a fila de "seguir".
    /// Falha na importação não impede nada: vira status `falhou` e o Início oferece "Tentar de novo";
    /// a fila espera a próxima abertura.
    func sincronizarAoAbrir() async {
        if case .falhou(let erro) = await importacaoDeSeguidos.importar() {
            Self.logger.info("seguidos iniciais não importados: \(String(describing: erro), privacy: .public)")
        }
        await seguirPessoa.reenviarPendentes()
    }

    /// Anuncia as reversões do reenvio da fila de "seguir" (ninguém estava na tela esperando a resposta).
    /// Quem tocou em Seguir no Perfil recebe o próprio resultado e anuncia lá. Roda enquanto o app estiver aberto.
    func anunciarReversoesDaFila() async {
        for await reversao in seguirPessoa.reversoes {
            announcer.announce(Self.mensagem(reversao))
        }
    }

    /// "Não foi possível seguir Ana Ribeiro. Tente de novo." (o estado que voltou é o contrário do pedido).
    /// Mesma frase do Perfil: o texto mora no DesignSystem.
    static func mensagem(_ reversao: ReversaoSeguir) -> String {
        FormatoSeguir.mensagemDeReversao(nome: reversao.pessoa.nome, queriaSeguir: !reversao.seguindo)
    }

    /// Banco em disco; se não abrir (disco cheio, arquivo corrompido), cai para memória e o app segue
    /// como cache vazio. Hoje a migration é uma tabela só e roda no launch; quando as tabelas crescerem,
    /// abrir e migrar fora da main thread.
    private static func openDatabase() -> AppDatabase {
        do {
            return try AppDatabase.onDisk()
        } catch {
            logger.error("banco em disco indisponível, usando memória: \(String(describing: error), privacy: .public)")
        }
        do {
            return try AppDatabase.inMemory()
        } catch {
            // Invariável: SQLite em memória com as migrations do próprio app não falha; se falhar, é bug de migration
            // (que os testes de Database pegam antes). Não há estado útil para seguir sem o cache.
            preconditionFailure("banco em memória não abriu: \(error)")
        }
    }

    private static func appVersion(_ bundle: Bundle) -> String {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version) (\(build))"
    }

    #if DEBUG
    /// Hosts que aceitam HTTP sem TLS com `-api_base` (os mesmos do `scripts/ats-debug.sh`).
    static let hostsLocais: Set<String> = ["localhost", "127.0.0.1", "10.0.2.2"]

    /// Chave de Debug `-api_base <url>` (D-40): backend de verdade no lugar das fixtures.
    /// `https` vale para qualquer host; `http`, só para `hostsLocais`. Valor inválido é ignorado (com log)
    /// e o app segue como se a chave não existisse.
    static func apiBase(launchArguments: [String]) -> APIEnvironment? {
        guard let valor = LaunchArguments(launchArguments).value("-api_base") else { return nil }
        guard let url = URL(string: valor), let host = url.host()?.lowercased(), !host.isEmpty,
              url.scheme == "https" || (url.scheme == "http" && hostsLocais.contains(host))
        else {
            logger.error("api_base ignorado (use https, ou http só em localhost, 127.0.0.1 e 10.0.2.2): \(valor, privacy: .public)")
            return nil
        }
        return APIEnvironment(baseURL: url)
    }

    /// Configuração das fixtures do contrato copiadas para o bundle pelo script de build (`nil` = rede real).
    /// Argumentos de launch (UI tests, Trail):
    /// - `-fixtures_falha YES`: toda chamada responde 503;
    /// - `-fixtures_latencia_ms <n>`: latência fixa em vez de 400–900 ms.
    /// - `-fixtures NO`: desliga as fixtures (vai à rede de verdade).
    /// - `-fixtures_dinheiro vazio|falha_1`: variante da seção Dinheiro (D-31; `api.md` § Fixtures da seção Dinheiro).
    static func fixtureConfiguration(environment: APIEnvironment, launchArguments: [String], bundle: Bundle) -> FixtureConfiguration? {
        let arguments = LaunchArguments(launchArguments)
        guard arguments.bool("-fixtures") ?? true else { return nil }
        guard let store = FixtureStore.bundled(in: bundle) else {
            logger.error("fixtures não encontradas no bundle (o script de build roda só em Debug)")
            return nil
        }
        var configuration = FixtureConfiguration(
            resolver: APIFixtureResolver(dinheiro: .init(argumento: arguments.value("-fixtures_dinheiro"))),
            store: store,
            failAll: arguments.bool("-fixtures_falha") ?? false,
            hosts: environment.baseURL.host().map { [$0] }
        )
        if let milliseconds = arguments.double("-fixtures_latencia_ms") {
            let seconds = max(0, milliseconds) / 1000
            configuration.latency = seconds...seconds
        }
        return configuration
    }
    #endif
}

/// Token de acesso guardado no Keychain. Sem login no MVP: sempre vazio, nenhuma chamada leva `Authorization`.
struct SecretTokenStore: TokenStore {
    static let account = "auth_token"
    let secrets: any SecretStore

    func currentToken() async -> AuthToken? {
        (try? secrets.string(for: Self.account)).flatMap { $0 }.map(AuthToken.init)
    }

    func save(_ token: AuthToken?) async {
        if let token {
            try? secrets.set(token.value, for: Self.account)
        } else {
            try? secrets.remove(Self.account)
        }
    }
}

/// UF do "Seu estado" do Explorar nas `Preferences` do aparelho (chave `explorar_uf`; PB na primeira abertura).
struct UFNasPreferencias: PreferenciaDeUF {
    static let chave = PreferenceKey<String>("explorar_uf", default: UnidadeFederativa.padrao)
    let preferences: any Preferences

    func ufSalva() -> String {
        UnidadeFederativa.sigla(preferences.value(for: Self.chave)) ?? UnidadeFederativa.padrao
    }

    func salvar(_ uf: String) {
        preferences.set(uf, for: Self.chave)
    }
}

/// Leitura de argumentos de launch no formato `-chave valor`.
struct LaunchArguments {
    private let arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = arguments
    }

    func value(_ key: String) -> String? {
        guard let index = arguments.firstIndex(of: key), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    func bool(_ key: String) -> Bool? {
        switch value(key)?.uppercased() {
        case "YES", "TRUE", "1": true
        case "NO", "FALSE", "0": false
        default: nil
        }
    }

    func double(_ key: String) -> Double? {
        value(key).flatMap(Double.init)
    }
}
