import Domain
import Foundation
import Synchronization

// Dublês da aba Explorar (fictícios), no mesmo espírito do `FakePessoaRepository`.

extension ExemplosDeDominio {
    /// Pessoa de lista com presença.
    public static func pessoaComPresenca(
        _ id: String, nome: String, cargo: Cargo = .deputadaFederal, partido: String = "PEX", uf: String = "PB", presenca: Int? = 90
    ) -> PessoaComPresenca {
        let iniciais = nome.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return PessoaComPresenca(
            pessoa: PessoaResumo(id: .init(id), nome: nome, cargo: cargo, partido: partido, uf: uf, iniciais: iniciais),
            presencaPct: presenca
        )
    }

    /// Bancada com `quantos` itens na primeira página (`total` = tamanho da bancada inteira).
    public static func bancada(uf: String = "PB", casa: Casa = .camara, total: Int = 12, quantos: Int = 8) -> Bancada {
        let cargo: Cargo = casa == .camara ? .deputadoFederal : .senador
        let itens = (0..<quantos).map { indice in
            pessoaComPresenca("\(casa.rawValue)-\(uf)-\(indice)", nome: "Pessoa \(uf) \(indice)", cargo: cargo, uf: uf, presenca: 80 + indice)
        }
        return Bancada(uf: uf, casa: casa, total: total, itens: itens, proximoCursor: quantos < total ? "p2" : nil, atualizadoEm: dataBase)
    }
}

/// `BancadaRepository` em memória. `salvas` é o cache; `rede` decide a resposta de cada (UF, casa) — sem entrada,
/// devolve `ExemplosDeDominio.bancada(uf:casa:)`. Com `portao`, cada chamada de rede espera o teste abrir.
public actor FakeBancadaRepository: BancadaRepository {
    public private(set) var chamadas: [(uf: String, casa: Casa, cursor: String?, politica: PoliticaRede)] = []
    private var salvas: [String: Bancada]
    private var rede: [String: Result<Bancada, AppError>]
    private var portao: Portao?

    public init(salvas: [Bancada] = [], rede: [String: Result<Bancada, AppError>] = [:]) {
        self.salvas = Dictionary(salvas.map { (Self.chave($0.uf, $0.casa), $0) }, uniquingKeysWith: { _, ultimo in ultimo })
        self.rede = rede
    }

    /// Chave de `rede`: "PB/camara".
    public static func chave(_ uf: String, _ casa: Casa) -> String { "\(uf)/\(casa.rawValue)" }

    public func responder(_ uf: String, _ casa: Casa, _ resultado: Result<Bancada, AppError>) {
        rede[Self.chave(uf, casa)] = resultado
    }

    public func segurarProximas(em portao: Portao?) {
        self.portao = portao
    }

    public func bancadaSalva(uf: String, casa: Casa) async -> Bancada? {
        salvas[Self.chave(uf, casa)]
    }

    public func buscarBancada(uf: String, casa: Casa, cursor: String?, politica: PoliticaRede) async throws -> Bancada {
        chamadas.append((uf, casa, cursor, politica))
        if let portao { await portao.esperar() }
        try Task.checkCancellation()
        let resultado = rede[Self.chave(uf, casa)] ?? .success(ExemplosDeDominio.bancada(uf: uf, casa: casa))
        let bancada = try resultado.get()
        salvas[Self.chave(uf, casa)] = bancada
        return bancada
    }
}

/// `BuscaRepository` em memória. `respostas[termo]` decide o resultado (sem entrada = nenhum resultado).
public actor FakeBuscaRepository: BuscaRepository {
    public private(set) var termos: [String] = []
    private var respostas: [String: Result<[PessoaComPresenca], AppError>]

    public init(respostas: [String: Result<[PessoaComPresenca], AppError>] = [:]) {
        self.respostas = respostas
    }

    public func responder(_ termo: String, _ resultado: Result<[PessoaComPresenca], AppError>) {
        respostas[termo] = resultado
    }

    public func buscar(_ termo: String) async throws -> [PessoaComPresenca] {
        termos.append(termo)
        return try (respostas[termo] ?? .success([])).get()
    }
}

/// `PreferenciaDeUF` em memória.
public final class FakePreferenciaDeUF: PreferenciaDeUF {
    private let uf: Mutex<String?>

    public init(uf: String? = nil) {
        self.uf = Mutex(uf)
    }

    /// O que foi salvo (`nil` = nunca salvou).
    public var salva: String? { uf.withLock { $0 } }

    public func ufSalva() -> String { uf.withLock { $0 } ?? UnidadeFederativa.padrao }

    public func salvar(_ uf: String) { self.uf.withLock { $0 = uf } }

    /// Como o "Apagar dados deste aparelho": a preferência some e volta ao padrão.
    public func apagar() { uf.withLock { $0 = nil } }
}
