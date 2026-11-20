import Foundation

// Interfaces de repositório. As implementações concretas ficam no módulo Data (só o App as conhece);
// as features recebem estes protocolos pela factory.
//
// Convenção de erro: os métodos `throws` lançam `AppError` ou `CancellationError` (a tela saiu,
// não mostre nada). Fluxos (`AsyncStream`) vêm do banco local e terminam quando quem observa cancela.

/// Como uma leitura da rede trata o cache HTTP.
public enum PoliticaRede: Sendable, Hashable {
    /// Segue o cache HTTP do servidor (e entra num GET idêntico já em voo).
    case padrao
    /// Sempre vai à rede (pull-to-refresh).
    case ignorarCache
}

/// Perfil de parlamentar: cache local (SQLite) + rede, em *stale-while-revalidate*.
/// Ler o salvo e revalidar são passos separados; quem decide a ordem é o `ObterPerfil`.
public protocol PessoaRepository: Sendable {
    /// O que está salvo no aparelho (`nil` = nunca carregado).
    func pessoaSalva(_ id: Pessoa.ID) async -> Pessoa?
    /// Busca na rede, grava no cache e devolve a versão nova.
    func revalidarPessoa(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> Pessoa
    /// Fluxo reativo do cache: emite o valor atual e cada gravação seguinte.
    func observarPessoa(_ id: Pessoa.ID) -> AsyncStream<Pessoa?>
}

/// Seção Dinheiro do Perfil (`GET /v1/pessoas/{id}/dinheiro`): cache local (tabela `dinheiro`) + rede, em
/// *stale-while-revalidate*, com os mesmos nomes de método do `PessoaRepository` (D-12). Sem paginação.
public protocol DinheiroRepository: Sendable {
    /// O que está salvo no aparelho (`nil` = nunca carregado).
    func dinheiroSalvo(_ id: Pessoa.ID) async -> DinheiroDaPessoa?
    /// Busca na rede, grava no cache e devolve a versão nova.
    func revalidarDinheiro(_ id: Pessoa.ID, politica: PoliticaRede) async throws -> DinheiroDaPessoa
    /// Fluxo reativo do cache: emite o valor atual e cada gravação seguinte.
    func observarDinheiro(_ id: Pessoa.ID) -> AsyncStream<DinheiroDaPessoa?>
}

/// Posts de um parlamentar, paginados por cursor, com as páginas guardadas em `feed_pagina`.
public protocol PostsRepository: Sendable {
    /// Páginas salvas, juntas e em ordem, com o cursor da próxima página não salva (`nil` = nada salvo).
    func postsSalvos(de pessoa: Pessoa.ID) async -> PaginaPosts?
    /// Busca uma página na rede e grava no cache. `cursor == nil` (primeira página) substitui as páginas salvas.
    func buscarPosts(de pessoa: Pessoa.ID, cursor: String?, politica: PoliticaRede) async throws -> PaginaPosts
    /// Um post salvo no aparelho, por id (`nil` = não está salvo). Usado pela tela do post e pelo deep link.
    func postSalvo(_ id: Post.ID) async -> Post?
    /// Fluxo reativo dos posts salvos da pessoa, em ordem.
    func observarPosts(de pessoa: Pessoa.ID) -> AsyncStream<[Post]>
}

/// Envio de "seguir"/"deixar de seguir" ainda não confirmado pelo servidor (tabela `fila_envio`).
public struct EnvioSeguir: Sendable, Hashable {
    public let pessoa: PessoaResumo
    /// Intenção mais recente: `true` = seguir, `false` = deixar de seguir.
    public let seguir: Bool
    public let tentativas: Int
    public let criadoEm: Date

    public init(pessoa: PessoaResumo, seguir: Bool, tentativas: Int, criadoEm: Date) {
        self.pessoa = pessoa
        self.seguir = seguir
        self.tentativas = tentativas
        self.criadoEm = criadoEm
    }
}

/// Quem o usuário segue. **Fica só no aparelho** (tabela `seguido`, LGPD): o app nunca usa a lista do
/// servidor como fonte de verdade; a API só recebe o POST/DELETE do contrato.
public protocol SeguindoRepository: Sendable {
    func estaSeguindo(_ id: Pessoa.ID) async throws -> Bool
    /// Grava no aparelho (sem rede).
    func marcar(_ pessoa: PessoaResumo, seguindo: Bool) async throws
    /// Envia ao servidor (`POST`/`DELETE /v1/seguindo/{id}`).
    func enviar(_ id: Pessoa.ID, seguindo: Bool) async throws
    /// Guarda (ou substitui, por pessoa) um envio para reenviar depois.
    func enfileirar(_ envio: EnvioSeguir) async throws
    func removerDaFila(_ id: Pessoa.ID) async throws
    /// Envios pendentes, do mais antigo para o mais novo.
    func pendentes() async throws -> [EnvioSeguir]
    /// Fluxo reativo da lista de seguidos (ordem: quem foi seguido primeiro).
    func observarSeguidos() -> AsyncStream<[PessoaResumo]>
    /// Fluxo reativo de "estou seguindo esta pessoa?".
    func observarSeguindo(_ id: Pessoa.ID) -> AsyncStream<Bool>
}

/// Andamento da importação inicial dos seguidos (`GET /v1/seguindo`, uma vez por instalação).
public enum StatusImportacao: Sendable, Hashable {
    /// Ainda não terminou (inclui "ainda não começou": o app importa ao abrir).
    case importando
    /// Importou agora ou já tinha importado antes.
    case concluida
    /// Falhou; `importar()` tenta de novo.
    case falhou(AppError)
}

/// Importação inicial dos seguidos, com status observável pela tela (Início: carregando, erro com
/// "Tentar de novo"). A lista em si continua vindo do `SeguindoRepository` (banco local).
public protocol ImportacaoDeSeguidos: Sendable {
    /// Emite o status atual e cada mudança. Termina quando quem observa cancela.
    func observarStatus() -> AsyncStream<StatusImportacao>
    /// Importa se ainda não importou; com uma importação em curso, espera por ela. Não lança: o resultado
    /// vai para o status (e volta aqui).
    @discardableResult
    func importar() async -> StatusImportacao
}
