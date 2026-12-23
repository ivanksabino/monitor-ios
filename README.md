# Monitor Cidadão — iOS

App nativo em Swift 6 / SwiftUI (iOS 18+). Os contratos comuns com o Android ficam em `../contracts`
(arquitetura, a11y, API, telas, tokens e fixtures) e são **só leitura** a partir deste repo.

Todo conteúdo de teste é fictício.

## Requisitos

- Xcode 26.2 (Swift 6.2), simulador iOS 18.6 (`iPhone 16 Pro`)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- A pasta `../contracts` ao lado deste repo (ou `MONITOR_CONTRACTS_DIR` apontando para ela)

## Gerar o projeto

O `MonitorCidadao.xcodeproj` **não é versionado**: ele é gerado a partir do `project.yml`.

```bash
xcodegen generate
open MonitorCidadao.xcodeproj
```

Rode `xcodegen generate` de novo sempre que mudar o `project.yml` ou adicionar arquivos em `App/`.
Arquivos novos em `Packages/MonitorKit` entram sozinhos (é um pacote SwiftPM).

### Versões fixadas (Package.resolved)

O `Package.resolved` versionado é **`Packages/MonitorKit/Package.resolved`**. O `xcodegen generate` o copia
para `MonitorCidadao.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
(`scripts/sincronizar-package-resolved.sh`, via `postGenCommand`), que é o arquivo que o build do app usa.
Assim o GRDB do app é sempre a versão fixada, mesmo em máquina limpa.

- Atualizar o GRDB: `cd Packages/MonitorKit && swift package update`, depois `xcodegen generate`.
- CI: passe `-onlyUsePackageVersionsFromResolvedFile` ao `xcodebuild` (falha se algo tentar resolver outra versão).

## Build e testes

```bash
# build do app
xcodebuild -project MonitorCidadao.xcodeproj -scheme MonitorCidadao \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.6' build

# todos os testes: os do app (hospedados, ex. Keychain) + os de cada módulo do pacote
xcodebuild -project MonitorCidadao.xcodeproj -scheme MonitorCidadao \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.6' test

# só o pacote (mais rápido)
cd Packages/MonitorKit
xcodebuild -scheme MonitorKit-Package -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.6' test
```

> O `OS=18.6` é necessário: sem ele o `xcodebuild` procura o iPhone 16 Pro no runtime mais novo (`OS:latest`),
> onde ele não existe nesta máquina.

Testes usam **Swift Testing**. As suítes do pacote rodam como testes de lógica no simulador; as que precisam
de entitlement (Keychain) ficam em `App/Tests`, hospedadas no app.

## Estrutura

```
project.yml                  → gera MonitorCidadao.xcodeproj
App/                         → casca: @main, AppContainer (raiz de composição), recursos, Info.plist
  Sources/  Resources/  Tests/
Packages/MonitorKit/         → todo o resto, um target por módulo da arquitetura
  Sources/<Módulo>/  Tests/<Módulo>Tests/
scripts/
  copiar-fixtures.sh         → fase de build: contracts/fixtures → Fixtures/ no bundle (só Debug)
  ats-debug.sh               → fase de build: HTTP para o backend local no Info.plist (só Debug)
  verificar-dependencias.py  → fase de build: falha se um import ou o Package.swift violar as regras
  gerar-certificados-teste.sh→ regenera os certificados de teste do pinning/mTLS (cliente via CA intermediária)
  sincronizar-package-resolved.sh → postGenCommand: copia o Package.resolved do pacote para o .xcodeproj
```

### Módulos e regras de dependência

Os nomes seguem `contracts/arquitetura.md` §2 e as regras estão nas dependências dos targets do `Package.swift`:

```
App ──▶ Feature* ──▶ Domain, DesignSystem, Routing, Analytics, FeatureFlags
App ──▶ Data ──▶ Domain, APIClient, Database
APIClient ──▶ Network   (reexportado: o Data enxerga NetworkError pelo APIClient)
DesignSystem ──▶ ImageLoader
Network, ImageLoader, Storage, Database ──▶ (nada do domínio)
```

Decisões complementares ao `arquitetura.md` §2 (o Android espelha):

- **Feature → Analytics, FeatureFlags.** A feature registra eventos (`Analytics.track`) e lê flags
  (`FeatureFlags.isEnabled`) pelas fachadas/protocolos; sinks e provedores concretos são escolhidos no App.
  Android: `:feature:*` → `:core:analytics`, `:core:featureflags`.
- **Data → Network só via APIClient.** O `APIClient` faz `@_exported import Network`; o `Data` importa só
  `APIClient` e traduz `NetworkError → AppError` (`AppError.init?(_:)`; `cancelado` vira `nil`).
  `import Network` direto no `Data` continua proibido. Android: `:data:api` com `api(project(":core:network"))`.

Desvios de forma em relação ao `arquitetura.md` (mesmo papel, mesmo nome):

| Peça | Contrato | iOS | Por quê |
|---|---|---|---|
| `Endpoint` | protocolo genérico `Endpoint<Response>` | `struct Endpoint<Response>` | um valor por chamada, com membros estáticos no `APIClient`: o uso fica `client.send(.postsDaPessoa(id, cursor: c))`, igual ao contrato, sem um tipo por endpoint |
| `Router.path` | `NavigationPath` | `[Route]` | inspecionável em teste e o deep link monta a pilha inteira; o `NavigationStack` aceita os dois |
| `DeepLink` | — | `DeepLink(tab:stack:)` | mesmo nome do Android (`stack`) |

O Xcode compila todos os targets na mesma pasta, então um `import` não declarado **ainda compilaria**
(ex.: uma feature importando outra). Por isso o `scripts/verificar-dependencias.py` roda antes do build
do app e falha nesses casos. Rode à mão com `scripts/verificar-dependencias.py`.

Os produtos do pacote são **estáticos** de propósito: o target `Network` tem o mesmo nome do
`Network.framework` da Apple. Se o Xcode o promovesse a framework dinâmico (acontece quando dois targets
linkam o mesmo produto), ele encobriria o do sistema e o app quebraria ao carregar. Uma fase de build do app
falha se um `Network.framework` próprio aparecer embutido. Por isso o target de teste do app não linka
produtos do pacote: ele usa os símbolos do app hospedeiro.

Única dependência externa: [GRDB](https://github.com/groue/GRDB.swift) 7.x, só no target `Database`.

## Rede

- `HTTPClient` (actor) → dedup de GET idêntico em voo → cadeia de `Interceptor` (headers, token, retry, log) →
  `RequestScheduler` (prioridade `alta`/`utilidade`/`fundo`, teto por host) → `URLSessionTransport`.
- Retry só em método idempotente, backoff exponencial com jitter, respeitando `Retry-After`. Falha de
  transporte só repete se for transitória (`timedOut`, `networkConnectionLost`, `cannotConnectToHost`,
  `notConnectedToInternet`, `dnsLookupFailed`); erro determinístico ou de interceptador não repete.
- Dedup só para GET `.padrao`: `.ignorarCache` (pull-to-refresh) sempre vai à rede. Quem entra num voo herda
  a prioridade de quem chegou primeiro.
- Redirect para outra origem (scheme, host ou porta) nunca leva o `Authorization`.
- Erros sempre como `NetworkError` (`throws(NetworkError)`).
- **Pinning SPKI e mTLS (PKCS#12) estão implementados e testados, mas desligados**: o `AppContainer` usa
  `TransportSecurity.default` e nada no app passa outra configuração.
  - Pins por host (`.spki(pinsPorHost:)`); host fora do mapa segue a validação padrão.
  - Pin recusado chega como `NetworkError.segurancaTransporte` (não como `.cancelado`).
  - mTLS envia a cadeia intermediária do `.p12` (guardada no Keychain junto com a identidade).

### Fixtures (Debug)

Em Debug, as respostas do `contracts/api.md` vêm de `contracts/fixtures` copiadas para o bundle pelo
`scripts/copiar-fixtures.sh` e servidas pelo `FixtureURLProtocol`, dentro da pilha de rede real.
Em Release o script não copia nada e o código de fixtures nem compila (`#if DEBUG`).

Argumentos de launch (Debug):

| Argumento | Efeito |
|---|---|
| `-fixtures_latencia_ms 0` | latência fixa (padrão: sorteio entre 400 e 900 ms) |
| `-fixtures_falha YES` | toda chamada responde 503 (modo falha) |
| `-fixtures NO` | desliga as fixtures |
| `-api_base http://127.0.0.1:8080` | API real no lugar das fixtures (D-40). `https` em qualquer host; `http` só em `localhost`, `127.0.0.1` e `10.0.2.2` (em outro domínio ou IP público o ATS bloqueia e a tela mostra erro; IP de rede privada, como 192.168.x, o sistema deixa passar). URL inválida é ignorada, com log |
| `-ff_<flag> YES/NO` | sobrescreve uma feature flag (ex.: `-ff_alertas NO`, `-ff_mostraDinheiro NO`) |
| `-fixtures_dinheiro vazio` | seção Dinheiro: `dinheiro_{id}_vazio.json` (se não existir, o normal) |
| `-fixtures_dinheiro parcial` | seção Dinheiro: `dinheiro_{id}_parcial.json` (se não existir, o normal): sem `emendas` e com um fornecedor com CPF (D-41, D-42) |
| `-fixtures_dinheiro falha_1` | seção Dinheiro: a **primeira** chamada da rota no processo responde 503 (com `Retry-After` longo, para o retry automático não mascarar); as seguintes, o arquivo normal |

Por chamada, `?fail=1` na URL também devolve 503. A configuração das fixtures é por sessão de rede
(`FixtureURLProtocol.register(_:in:)` devolve um `FixtureSession`), então containers e testes não se contaminam.
Os argumentos `-fixtures*`, `-api_base` e `-ff_*` só valem em Debug.

Com `-api_base`, os outros `-fixtures*` não têm efeito. O banco do aparelho é o mesmo: para não misturar com o que
as fixtures já salvaram (inclusive os seguidos iniciais), use uma instalação limpa ou "Apagar dados deste aparelho".
A exceção de ATS desses três hosts é posta no Info.plist só do Debug pelo `scripts/ats-debug.sh`; o build de
Release falha se o Info.plist tiver `NSAppTransportSecurity`.

## Dados (`Domain`, `APIClient`, `Database`, `Data`)

- **Números que podem faltar (D-39)**: `Pessoa.resumo`, `Pessoa.numeros`, `Mandato.numero` e os campos de dentro são
  opcionais do DTO à tela. `nil` some do Perfil (visual e a11y), zero aparece; segmento sem nenhum número mostra só
  `perfil_numeros_indisponiveis`.
- **Domain** (sem UI e sem framework de plataforma): entidades `Pessoa` (`Mandato`, `ResumoMandato`,
  `NumerosMandato`, `Patrimonio`), `PessoaResumo`, `Post` polimórfico (`Post.Tipo` com `.desconhecido(String)`,
  `Post.Bloco` placar / valor em destaque / fonte), `Pagina<Item>` (`PaginaPosts`), `Dinheiro` em centavos.
  Seção Dinheiro: `DinheiroDaPessoa` (o `Dinheiro` do contrato 02; o nome já era do valor em centavos) com `Cota`,
  `MesCota`, `CategoriaGasto`, `Fornecedor`, `Emendas`, `EmendaDestino`, `OutrosDestinos`, `PatrimonioDeclarado`
  (o `Patrimonio` do contrato 02), `DeclaracaoBens`, `FonteDado`, `AnoMes` e `Casa`; `DinheiroRepository`
  (`dinheiroSalvo`, `revalidarDinheiro`, `observarDinheiro`).
  Protocolos `PessoaRepository`, `PostsRepository`, `SeguindoRepository`. Use cases só onde há regra:
  - `ObterPerfil`: cache primeiro (`pessoaSalva`), revalida na rede; emite `PerfilCarregado`
    (`mostrandoDadosSalvos` quando há cache e a rede falhou).
  - `SeguirPessoa` (`actor`): otimista (grava no aparelho antes da rede); sem conexão/cancelado → `fila_envio`
    (uma entrada por pessoa, vale a intenção mais recente; `reenviarPendentes()` no launch; desiste e reverte
    depois de `maxTentativas`); qualquer outra falha (503, 429, 404...) → reverte e devolve
    `.revertido(seguindo:erro:)` para a tela anunciar.
  - Repositórios lançam `AppError` ou `CancellationError` (`AppError.from(_:)` normaliza; cancelado = `nil`).
- **APIClient**: DTOs `Codable` no formato do `api.md` (`PessoaDTO`, `PessoaResumoDTO`, `SeguindoDTO`, `PostDTO`,
  `BlocoDTO`, `PaginaPostsDTO`) e os endpoints `.seguindo`, `.pessoa(id)`, `.postsDaPessoa(id, cursor:)`
  (página seguinte em prioridade `utilidade`), `.seguir(id)`, `.deixarDeSeguir(id)`. Bloco desconhecido ou
  malformado vira `BlocoDTO.desconhecido`; post malformado é pulado (`itensDescartados`). `JSONEncoder.api` é o
  simétrico do `JSONDecoder.api` (snake_case + ISO 8601), usado para guardar DTOs no cache.
- **Database** (GRDB): migrations numeradas `v0_fundacao` … `v8_conteudo` com as tabelas `conteudo` (`rota` da API como chave,
  `json` da resposta, `salvo_em`; conteúdo editorial do Entenda), `dinheiro` (`pessoa_id`, `ano`,
  `json` do contrato, `atualizado_em`), `pessoa` (JSON do
  contrato em `dados`), `post` (`tipo` em texto, `blocos` em JSON), `feed_pagina` (`dono` + `ordem`, `cursor`,
  `proximo_cursor`, ids em ordem), `seguido`, `fila_envio` (`tipo` + `alvo_id`, `payload` JSON). Registros são
  tipos simples (o Database não conhece o Domain). Observação reativa com `ValueObservation` exposta como
  `AsyncThrowingStream`. Primeira página salva de novo recomeça a lista; posts órfãos são apagados.
- **Data**: mapeamento DTO → entidade e entidade/DTO ↔ registro (fica aqui porque o APIClient não pode
  importar o Domain), `DefaultPessoaRepository`, `DefaultPostsRepository`, `DefaultSeguindoRepository` e o
  `CursorPaginator<Item>` (`@MainActor @Observable`, lê de um `PageSource` com `cached`/`fetch`): `loadFirst()`
  mostra o salvo e revalida a primeira página (*stale-while-revalidate*), `loadNextIfNeeded(atual:)` (id do item)
  com `limiar`, `refresh()` (ignora cache HTTP), `retry()` (repete exatamente o que falhou), trava contra carga
  simultânea e cursor repetido, pedido feito durante uma carga guardado e reavaliado ao fim dela (`pedidoAdiado`),
  dedup por id, resposta velha descartada por geração. `PageState` com `StatusPagina` (`ocioso` /
  `carregandoPrimeira` / `carregandoMais` / `erro(_, primeiraPagina:)` / `fim`), `doCache` e `erroRevalidacao`
  (falha de revalidação ou refresh com itens na tela não vai para o rodapé).
  O contrato (protocolo `Paginator<Item>` + `PageState`) fica no Domain, para a feature recebê-lo pela
  factory sem importar o Data.
- **Seguidos só no aparelho** (LGPD): a lista vive na tabela `seguido`; `GET /v1/seguindo` só é importado
  **uma vez**, na primeira abertura (`importarSeguidosIniciais`), e a API só recebe o POST/DELETE.
  O andamento da importação é observável (`ImportacaoDeSeguidos` no Domain, `DefaultImportacaoDeSeguidos` no Data):
  o Início fica no esqueleto enquanto ela não termina com a lista vazia e mostra erro com "Tentar de novo" se falhar.
- O `AppContainer` cria os repositórios concretos, `ObterPerfil`, `SeguirPessoa` e `makePaginatorPosts(_:)`, e
  roda `sincronizarAoAbrir()` (importação inicial + reenvio da fila) no launch.

## Design system (`DesignSystem`)

- **Tokens** do Híbrido (`contracts/design/tokens.json`) nos dois temas: `DSColor` (cores dinâmicas claro/escuro),
  `DSTextStyle` + `.dsFont(_:)` (fonte, entrelinha e tracking escalando com Dynamic Type via
  `Font.custom(_:size:relativeTo:)` e `@ScaledMetric`), `DSSpace`, `DSRadius`, `DSTouch.minimum` (44 pt).
  Um teste confere cores e tipografia contra o `tokens.json` do contrato.
- **Fontes** (OFL) em `Sources/DesignSystem/Resources/Fonts`: Newsreader e Inter variáveis (renomeadas para
  `*-Variable.ttf`) e IBM Plex Mono. Registradas em runtime (`DSFonts.registerIfNeeded()`, chamado no launch e
  sozinho na primeira fonte usada); sem `UIAppFonts` no Info.plist. Pesos pelas instâncias nomeadas
  (`NewsreaderRoman-Bold`, `Inter-Regular_Bold`...).
- **Strings** do DS no String Catalog do pacote (`Resources/Localizable.xcstrings`, pt-BR, com plurais).
- **Componentes** (todos seguindo `a11y-nativo.md`): `PrimaryButton`, `SecondaryButton`, `ToggleButton`
  (Seguir: nome fixo, estado no valor, `.isToggle`), `CircleIconButton` (nome obrigatório), `Chip`,
  `StatusChipsGroup` (um elemento), `StatCard` (um elemento, label humano), `SegmentedTabs` e `SectionTabs`
  (contrato de abas: contêiner `.contain` + `.isTabBar` com nome, itens botão + `.isSelected`, troca idempotente),
  `SectionHeader` / `.heading(.h1/.h2/.h3)`, `VisuallyHiddenHeading` / `.visuallyHiddenHeading(_:)` (título só para o leitor), `PostCard` + `GenericPostCard` (casca + blocos placar, valor em
  destaque e fonte; bloco desconhecido ignorado; tipo desconhecido vira genérico), `PresenceGrid` (imagem com
  resumo), `DataRow` e `DataCard` (mono, label humano), `ListFooter` (carregando / erro com "Tentar de novo" /
  fim), `SkeletonView` (parado com Reduzir movimento), `A11yAnnouncer` (único ponto de anúncio).
- **Layout que reflui**: `AdaptiveGrid` (2 → 1 coluna em tamanho de acessibilidade) e `AdaptiveStack`
  (linha → coluna quando não cabe).
- **Seção Dinheiro**: `MonthBarChart` (resumo como imagem + meses no contrato de abas; lista de meses em tamanho de
  acessibilidade, D-27), `ValueRow` (uma parada por linha; valor desce em AX), `ProportionBar` (decorativa ou imagem),
  `ValueTile` (um elemento, valor primeiro), `NoteCard` (`data/*`, um elemento, overline não é título) e
  `ExternalLinkRow` (papel de link + dica "Abre no navegador", 44 pt).
- **Formatadores pt-BR**: `FormatoData` (longa "8 de março de 2027", dia 1 ordinal "1º de março de 2027", para o leitor, curta "08/03"; fuso de
  Brasília por padrão), `FormatoDinheiro` (compacto "R$ 8,4 mi", por extenso "8,4 milhões de reais", completo
  "R$ 112.340,18"; e `compactoDetalhe`/`porExtensoDetalhe` da seção Dinheiro: "R$ 112,3 mil", "R$ 1,24 mi", "1,24 milhão
  de reais"; `percentual`), nomes e siglas de mês (`nomeDoMes`, `siglaDoMes`), `FormatoPresenca` ("Presente em 18 dos últimos 20 dias com sessão; ausente no 6º e no 15º").
- O DS não conhece o `Domain`: a feature converte `Post` em `PostCardModel`.
- **Nomes espelhados com o Android** (arquitetura §0 e §7): `PostCardModel` + `PostTipo` + `PostBloco`,
  `PostCard` / `GenericPostCard` / `PostCardShell`, `Chip` + `ChipModel` + `ChipTone`, `StatusChipsGroup`,
  `TabOption`, `ListFooterState` (`ocioso` / `carregando` / `erro` / `fim`). O **`PostRenderer` da arquitetura
  §7 é o `PostCard`** (casca + blocos) nas duas plataformas; não existe um tipo com o nome `PostRenderer`.
- **Contraste**: todo par texto/fundo usado pelos componentes é medido em `TokensTests` (≥ 4,5:1, claro e
  escuro, com e sem Aumentar contraste). `graph/neutral` é só para barras e marcadores, nunca para texto.
  `text/muted`, `line/border` e `graph/neutral` têm variante de alto contraste (`accessibilityContrast == .high`).
- **Fidelidade ao protótipo**: abas segmentadas 14/700 (`.tab`), abas de seção 14/600 (`.sectionTab`), chip de
  tipo do post 12/700 (`.chipBold`), overline e rodapé de fontes do card "Em números" em mono 11/500
  (`.dataOverline`, `DataCardFooter`). Botões ficam com o raio `radius/md` = 12 do `tokens.json` (o protótipo usa
  10; vale o token).
- Previews: catálogo em claro, escuro e AX3 (`Previews/Catalogo.swift`), mais previews por componente.

## Imagens (`ImageLoader`)

`ImageLoader` (actor) próprio: `URLCache` em disco (sessão de imagens criada por `ImageLoader.makeTransport`,
com a mesma `TransportSecurity` do app) + `NSCache` decodificado por URL e tamanho + downsampling com ImageIO
fora da main thread + dedup de download (`RequestScheduler.deduplicated`) e de decodificação + prioridade e teto
por host (`alta` para a tela, `utilidade` para `prefetch`) + `cancelPrefetch`. A view `RemoteImage` pede o
tamanho exibido × escala da tela, cancela com o `.task(id:)` e é decorativa (fora da árvore de acessibilidade)
a menos que receba `accessibilityLabel`. O `DesignSystem` reexporta o `ImageLoader`, então as features usam
`RemoteImage` importando só o DS. O `AppContainer` cria o carregador e o injeta em `\.imageLoader`.
Um pedido em `alta` que se junta a um download de prefetch ainda na fila **promove** o voo (`SharedPriority`):
ele passa à frente na fila do host e a `URLSessionTask` sai em `alta`. O `ImageLoader.shared` (padrão de previews
e views fora da raiz) não usa disco, para nunca dividir a pasta `Caches/ImagensRemotas` com o do `AppContainer`.

## Casca e telas (`App`, `Feature*`)

- **`AppContainer`** (raiz de composição): `HTTPClient` com `TransportSecurity.default` (pinning e mTLS desligados),
  fixtures em Debug, repositórios, use cases, `AppNavigation` (aba selecionada + um `Router` por aba) e o
  `A11yAnnouncer` único. Anuncia também as reversões do reenvio da fila de "seguir" (`anunciarReversoesDaFila`).
- **`AppFactory`**: implementa `FeedFactory`, `PerfilFactory`, `ExplorarFactory`, `EntendaFactory`,
  `ParticipeFactory` e `VoceFactory`; é o único `switch` de `Tab` → raiz, `Route` → tela e `Sheet` → tela.
  Devolve enums (`RaizDaAba`, `TelaDaRota`, `TelaDaSheet`) para os testes conferirem o destino sem renderizar.
- **`RootView`**: `TabView` nativa com 5 abas (Início, Explorar, Entenda, Participe, Você; ids `tab_<nome>`), cada uma
  com `NavigationStack(path:)` ligado ao seu `Router` e `.sheet(item:)` montada pela factory. Tocar na aba já
  selecionada volta à raiz dela (`AppNavigation.select`); `Router.push` ignora a rota igual à do topo (D-10).
  A aba é `Routing.Tab` (no App, qualificada: `Tab` sozinho colide com `SwiftUI.Tab`).
- **Deep link** `monitorcidadao://perfil/{id}` (`.onOpenURL` → `AppNavigation.open(url:)`): seleciona Início, fecha a
  sheet da aba e troca a pilha por `[.perfil(id)]`. O Compartilhar do Perfil envia esse mesmo link.
  `monitorcidadao://perfil/{id}/dinheiro` abre o Perfil já na seção Dinheiro (`Route.perfil(id, secao: .dinheiro)`,
  `PerfilSecao` no Routing); seção desconhecida cai em Posts.
- **Início** (`FeatureFeed`, `FeedView` + `FeedViewModel`): "Quem você segue" (h1) observando a tabela `seguido`; cada linha é um botão
  ("Ana Ribeiro, Deputada federal, PEX, Paraíba", id `inicio_pessoa_<id>`) que empilha o Perfil.
- **Perfil** (`FeaturePerfil`): `PerfilViewModel` (`state` + `send(action)`, mesmas ações do Android) e `PerfilView`
  seguindo `contracts/telas/01-perfil.md`: capa com Voltar/Compartilhar, h1, chips, Seguir otimista (reversão anunciada),
  Alertas (sheet com devolução de foco), segmentado Resumo/Em números idempotente, seções (só Posts com conteúdo),
  lista paginada com rodapé carregando/erro/fim, pull-to-refresh, estados carregando/erro/cache revalidando/offline.
  Seção **Dinheiro** (`telas/02-dinheiro.md`, flag `mostraDinheiro`): `DinheiroViewModel` filho, criado por
  `PerfilFactory.makeDinheiro(id)` na primeira abertura do chip (ou pelo deep link) e mantido enquanto o Perfil existir;
  `DinheiroView` no lugar da lista (cota com gráfico e mês selecionável, categorias, fornecedores + link das notas,
  emendas, patrimônio, "Como ler", fontes; estados carregando / erro com "Tentar de novo" / vazio / aviso de cache).
  Pull-to-refresh com Dinheiro selecionado revalida pessoa e dinheiro (não os posts).
  "Ver explicação" empilha `PostView` (placeholder com o título). A barra do sistema fica escondida no Perfil; o gesto de
  voltar continua só nessa pilha (modificador `.voltarComGesto()` do DesignSystem; não estende `UINavigationController`),
  e o gesto Z do VoiceOver (escape) também volta.
- **Explorar** (`FeatureExplorar`, `telas/03-explorar.md`): `ExplorarViewModel` (`state` + `send(action)`) e `ExplorarView`:
  h1, campo de busca próprio (nome "Buscar", traço nativo `searchField` via `TracoDeCampoDeBusca`, "Limpar busca" devolve o
  foco ao campo), "Seu estado" + "Mudar estado" (sheet `EscolherUFView` com as 27 UFs, seleção na semântica, foco devolvido ao
  gatilho, anúncio "Mostrando a bancada de Pernambuco"; UF em `Preferences` `explorar_uf` pelo `PreferenciaDeUF`, PB na primeira
  vez), "Sua bancada em Brasília" (h2) com o segmentado Câmara/Senado (contrato de abas, só na sessão), card com overline+total
  num h3 só, 3 linhas de pessoa (um botão cada) e "Ver os 12 deputados da Paraíba"; card tracejado do Entenda (troca de aba via
  `AppNavigation`), "Por tema" (grade 2 → 1 coluna em AX) e "Listas para fiscalizar" (abrem "Em breve"). Busca com debounce de
  300 ms, mínimo de 2 caracteres, anúncio único de resultados; `explorar_busca` registra só o tamanho do termo.
  Estados do card: esqueleto, erro com "Tentar de novo", cache + revalidando, offline com cache ("Mostrando dados salvos").
  `BancadaView` + `BancadaViewModel` (lista completa pelo `CursorPaginator` sobre o `BancadaRepository`, rodapé `bancada_*`) e
  `EmBreveView`. Rotas `.bancada(uf:casa:)` e `.emBreve(titulo:)`; deep links `monitorcidadao://explorar` e
  `monitorcidadao://explorar/bancada/{uf}/{casa}` (UF/casa inválida só seleciona a aba).
  Dados: `PessoaComPresenca`, `Bancada`, `BancadaRepository` (tabela `bancada`, migration `v7_bancada`, uma linha por página
  como `feed_pagina`), `BuscaRepository` (só rede), fixtures `/v1/bancada` e `/v1/busca` no `APIFixtureResolver`.
- **Entenda** (`FeatureEntenda`, `telas/04-entenda.md`): `EntendaViewModel` (`state` + `send(action)`) e `EntendaView`: h1,
  subtítulo, segmentado Federal/Estadual/Municipal (contrato de abas, grupo "Esfera de governo", só na sessão; ao trocar o foco
  fica no segmentado e nada é anunciado), linha de contexto num elemento só ("Paraíba. Aqui é para entender…"; a UF vem de
  `explorar_uf` pelo `PreferenciaDeUF`, relida a cada aparição; UF inválida → "Seu estado."), um card por poder com **um** h2
  (overline + nome, "Executivo: Presidência da República") e cada bloco como **um** elemento ("Faz: …"; tipo desconhecido
  ignorado), card tracejado "não existe", link "Ver a bancada…" que troca para a aba Explorar sem empilhar, card escuro do mito
  (tokens `bg/inverse` e `text/warning` do `tokens.json`, D-34; texto `data/ink`, borda `graph/neutral` só no escuro) e "Para saber mais" (h2 só para o leitor, uma
  linha = um botão) → `LeituraView` + `LeituraViewModel` (h1, seções h2, itens, rodapé "Fonte:" com links "<texto>. Abre fora do app" (D-33)
  abertos no navegador do sistema, "Atualizado em …"). Estados: esqueleto "Carregando o Entenda", erro + "Tentar de novo",
  cache + "Mostrando dados salvos". Dados: entidades em `Domain/Entenda.swift`, `EntendaRepository`
  (`DefaultEntendaRepository`: tabela `conteudo`, migration `v8_conteudo`, cache de 7 dias por rota, vencidos apagados na
  gravação), fixtures `/v1/entenda` e `/v1/entenda/leituras/{id}`. Rota `.leitura(id:)`; deep links `monitorcidadao://entenda`,
  `/entenda/{federal|estadual|municipal}` (o pedido passa pela `AppNavigation.esferaPedida` e a aba consome) e
  `/entenda/leitura/{id}`. Eventos `entenda_esfera {esfera}`, `entenda_leitura {id}`, `entenda_foi_explorar` e
  `tela_vista(entenda)`.
- **Você** (`FeatureAjustes`, `telas/05-voce.md`): `VoceViewModel` (`state` + `send(action)`) e `VoceView`: h1 + 4 h2
  (Notificações, Leitura, Privacidade, Sobre), cartão "Sem conta" (um texto) com "N pessoas que você segue" (botão que
  seleciona o Início; some sem dado, mesma regra do Início), 3 interruptores de aviso e o "Modo dados" (cada linha um nó:
  `accessibilityRepresentation` com o `Toggle` nativo, nome fixo, estado na semântica, id no mesmo nó), "Tamanho do texto"
  informativo, botão "Tema" com valor → sheet `EscolherTemaView` (seleção na semântica), "Apagar dados deste aparelho"
  (`.alert` destrutivo; anúncio "Dados deste aparelho apagados.") e Sobre (`.leitura(id)` na pilha da aba Você, mesma
  `LeituraView`). Escolhas em `AjustesNasPreferencias` (App, `@Observable`; chaves `notif_votos|gastos|resumo`,
  `modo_dados`, `tema`): a `RootView` aplica `preferredColorScheme` (automático = `nil`). `ApagarDadosNoAparelho` esvazia
  as tabelas de cache (`AppDatabase.apagarCache`), imagens (`ImageLoader.removeAll`, memória + `URLCache`), o cache HTTP e
  `Preferences.removeAll()`; `seguido`, `fila_envio` e `metadados` ficam. O Perfil abre em "Em números" com o modo dados
  (se a flag deixar) e o Explorar relê a UF ao aparecer. Deep link `monitorcidadao://voce`.
- **Participe** (`FeatureParticipe`, `telas/06-participe.md`): estático; `ParticipeViewModel` com efeito
  `abrirNoNavegador(URL)` e `abriu_link_externo {destino}` (sem `pessoa_id`), card "Em breve" (h2, chip decorativo) e dois
  links oficiais (papel de link, nome "<texto>. <subtítulo>. Abre fora do app"). Deep link `monitorcidadao://participe`.
- **Barra de abas** (`IdentificadoresDaTabBar`): `tab_<nome>` gravado nos itens e botões da `UITabBar` na aparição e, desde o
  BUG-013, **a cada layout da barra** (`ReaplicacaoNoLayout`: subclasse criada em tempo de execução, como o KVO, que só
  acrescenta o `layoutSubviews`), para o id sobreviver à recriação dos itens pelo SwiftUI.
- Strings: cada feature tem o seu String Catalog (`Sources/Feature*/Resources/Localizable.xcstrings`); rótulos das abas no
  catálogo do app.
- Testes: `FeaturePerfilTests` (carregar, paginar até o fim, erro de página + retry, seguir otimista + reversão com
  anúncio, troca idempotente de segmento, estados, navegação), `FeatureFeedTests` e `App/Tests/AppFactoryTests`
  (deep link → Router → factory). `TestSupport` traz `FakePaginator` e os dublês de repositório.

## Acessibilidade

Toda UI segue `../contracts/a11y-nativo.md` (VoiceOver desde a primeira tela, hierarquia de títulos,
agrupamento por unidade de sentido, estado fora do label, Dynamic Type até AX5, strings no String Catalog,
`accessibilityIdentifier` estável e separado do label). O app **não trava a orientação** (retrato e paisagem,
WCAG 2.1 SC 1.3.4): as telas se adaptam por size class e Dynamic Type.
