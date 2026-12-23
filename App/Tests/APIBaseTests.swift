import APIClient
import Database
import Domain
import Foundation
@testable import MonitorCidadao
import Synchronization
import Testing

/// D-40: `-api_base` manda as rotas para um backend de verdade no lugar das fixtures (só Debug).
@MainActor
@Suite("Chave de Debug api_base")
struct APIBaseTests {
    @Test("URL http(s) vira a base, sem fixtures (quem barra HTTP em outro host é o ATS)", arguments: [
        "http://127.0.0.1:8080", "http://localhost:8080", "http://10.0.2.2:8080", "https://api.exemplo.invalid",
        "http://192.168.0.10:8080",
    ])
    func aceita(url: String) throws {
        #expect(AppContainer.apiBase(launchArguments: ["App", "-api_base", url])?.baseURL.absoluteString == url)
        let container = AppContainer(launchArguments: ["App", "-api_base", url], database: try .inMemory())
        #expect(container.environment.baseURL.absoluteString == url)
        #expect(container.fixtures == nil)
    }

    @Test("URL inválida (outro esquema, sem host, vazia) é ignorada: seguem as fixtures", arguments: [
        "ftp://localhost", "127.0.0.1:8080", "isto não é url", "http://", " ",
    ])
    func recusa(url: String) throws {
        let container = AppContainer(launchArguments: ["App", "-api_base", url], database: try .inMemory())
        #expect(container.environment == .padrao)
        #expect(container.fixtures != nil)
    }

    @Test("Sem a chave nada muda: ambiente padrão e fixtures")
    func semChave() throws {
        let container = AppContainer(launchArguments: ["App"], database: try .inMemory())
        #expect(container.environment == .padrao)
        #expect(container.fixtures != nil)
    }

    @Test("HTTP em outro host: o ATS bloqueia e chega erro, sem voltar às fixtures", arguments: [
        "http://203.0.113.10:8080", "http://api.exemplo.invalid",  // IP privado (192.168.x, 10.x) o sistema deixa passar
    ])
    func httpEmOutroHost(url: String) async throws {
        let container = AppContainer(launchArguments: ["App", "-api_base", url], database: try .inMemory())
        do {
            _ = try await container.httpClient.send(.pessoa("cam-1001"))
            Issue.record("deveria falhar")
        } catch {
            // `.transporte` com a mensagem do ATS; sem o bloqueio viria `.semRede` ou `.timeout`.
            guard case .transporte(let motivo) = error else { Issue.record("veio \(error)"); return }
            #expect(motivo.contains("App Transport Security"), "\(motivo)")
        }
    }

    @Test("Ponta a ponta com um servidor HTTP local: o ATS do Debug deixa passar e a pessoa sem números carrega")
    func servidorLocal() async throws {
        let servidor = try ServidorLocal(corpo: """
        {"id":"real-1","nome":"Pessoa do servidor","cargo":"senador","partido":"PEX","uf":"PB","iniciais":"PS",
         "em_exercicio":true,"mandato":{"inicio":2027,"fim":2035},"atualizado_em":"2027-03-12T18:40:00-03:00"}
        """)
        defer { servidor.parar() }
        let container = AppContainer(
            launchArguments: ["App", "-api_base", "http://127.0.0.1:\(servidor.porta)/"], database: try .inMemory()
        )
        let pessoa = try await container.pessoaRepository.revalidarPessoa("real-1", politica: .padrao)
        #expect(pessoa.nome == "Pessoa do servidor")
        #expect(pessoa.resumo == nil && pessoa.numeros == nil && pessoa.mandato.numero == nil)
        #expect(await container.pessoaRepository.pessoaSalva("real-1") == pessoa)
        #expect(servidor.pedidos.first?.hasPrefix("GET /v1/pessoas/real-1 ") == true)
    }
}

/// Dublê do backend: HTTP/1.1 em 127.0.0.1, porta livre, sempre a mesma resposta 200.
private final class ServidorLocal: Sendable {
    let porta: UInt16
    private let socketDeEscuta: Int32
    private let linhas = Mutex<[String]>([])

    var pedidos: [String] { linhas.withLock { $0 } }

    init(corpo: String) throws {
        let escuta = socket(AF_INET, SOCK_STREAM, 0)
        var endereco = sockaddr_in()
        endereco.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        endereco.sin_family = sa_family_t(AF_INET)
        endereco.sin_addr.s_addr = inet_addr("127.0.0.1")
        var tamanho = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &endereco) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(escuta, $0, tamanho) == 0 && listen(escuta, 4) == 0 && getsockname(escuta, $0, &tamanho) == 0
            }
        }
        guard escuta >= 0, ok else { throw POSIXError(.EADDRNOTAVAIL) }
        socketDeEscuta = escuta
        porta = UInt16(bigEndian: endereco.sin_port)

        let resposta = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(corpo.utf8.count)\r\nConnection: close\r\n\r\n" + corpo
        Thread.detachNewThread { [weak self] in
            while true {
                let cliente = accept(escuta, nil, nil)
                guard cliente >= 0 else { return }   // `parar()` fechou o socket
                var buffer = [UInt8](repeating: 0, count: 8192)
                let lidos = read(cliente, &buffer, buffer.count)
                if lidos > 0 {
                    let pedido = String(decoding: buffer.prefix(lidos), as: UTF8.self)
                    self?.linhas.withLock { $0.append(String(pedido.prefix { $0 != "\r\n" })) }
                    _ = Array(resposta.utf8).withUnsafeBytes { write(cliente, $0.baseAddress, $0.count) }
                }
                close(cliente)
            }
        }
    }

    func parar() {
        shutdown(socketDeEscuta, SHUT_RDWR)
        close(socketDeEscuta)
    }
}
