import APIClient
import Data
import Domain
import Testing

@Suite("Data: NetworkError → AppError")
struct AppErrorMappingTests {
    @Test("Cancelamento não vira erro de tela")
    func cancelado() {
        #expect(AppError(NetworkError.cancelado) == nil)
    }

    @Test("Mapeamento por caso", arguments: [
        (NetworkError.semRede, AppError.semConexao),
        (.timeout, .semConexao),
        (.decodificacao("x"), .dadosInvalidos),
        (.segurancaTransporte, .desconhecido),
        (.transporte("x"), .desconhecido),
        (.http(HTTPFailure(status: 401)), .naoAutorizado),
        (.http(HTTPFailure(status: 404)), .naoEncontrado),
        (.http(HTTPFailure(status: 429, retryAfter: 2.2)), .muitasRequisicoes(tenteEmSegundos: 3)),
        (.http(HTTPFailure(status: 429)), .muitasRequisicoes(tenteEmSegundos: nil)),
        (.http(HTTPFailure(status: 503)), .servidorIndisponivel),
        (.http(HTTPFailure(status: 418)), .desconhecido),
    ])
    func mapeamento(entrada: NetworkError, esperado: AppError) {
        #expect(AppError(entrada) == esperado)
    }
}
