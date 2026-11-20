import Domain
import Foundation
import Testing

@Suite("Domínio")
struct DomainTests {
    @Test("Identificador é tipado e codifica como string simples")
    func identificador() throws {
        let id: Pessoa.ID = "cam-1001"
        let data = try JSONEncoder().encode(["id": id])
        #expect(String(decoding: data, as: UTF8.self) == #"{"id":"cam-1001"}"#)
        #expect(try JSONDecoder().decode([String: Pessoa.ID].self, from: data)["id"] == id)
        #expect(id.description == "cam-1001")
    }

    @Test("Tipo de post desconhecido não quebra")
    func tipoDesconhecido() {
        #expect(Post.Tipo(rawValue: "votou") == .votou)
        #expect(Post.Tipo(rawValue: "novo_tipo") == .desconhecido("novo_tipo"))
    }

    @Test("Dinheiro em centavos")
    func dinheiro() {
        #expect(Dinheiro(centavos: 11_234_018).reais == Decimal(string: "112340.18"))
        #expect(Dinheiro(centavos: 1) < Dinheiro(centavos: 2))
    }

    @Test("Erros que permitem tentar de novo")
    func tentarDeNovo() {
        #expect(AppError.semConexao.permiteTentarDeNovo)
        #expect(AppError.muitasRequisicoes(tenteEmSegundos: 30).permiteTentarDeNovo)
        #expect(!AppError.naoEncontrado.permiteTentarDeNovo)
    }
}
