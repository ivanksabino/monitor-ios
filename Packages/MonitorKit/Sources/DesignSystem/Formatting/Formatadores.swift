import Foundation

// Formatadores pt-BR do app. Duas saídas para o mesmo dado (a11y-nativo §7):
// - visual, curta ("08/03", "R$ 8,4 mi");
// - para o leitor de tela, humana ("8 de março de 2027", "8,4 milhões de reais").

/// Datas. Por padrão no fuso de Brasília: as datas da API são de fatos do Congresso (sessão, votação).
public enum FormatoData {
    public static let fusoPadrao = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt

    /// "8 de março de 2027" (para o leitor de tela e textos corridos). Dia 1 é ordinal: "1º de março de 2027"
    /// (D-25); os demais dias são cardinais.
    public static func longa(_ date: Date, timeZone: TimeZone = fusoPadrao) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = timeZone
        guard calendario.component(.day, from: date) == 1 else {
            return date.formatted(style(timeZone).day().month(.wide).year())
        }
        let mes = date.formatted(style(timeZone).month(.wide)).lowercased(with: .ptBR)
        let ano = String(calendario.component(.year, from: date))
        return L10n.tr("data.longa.primeiro_dia \(mes) \(ano)")
    }

    /// "08/03" (visual, em cards).
    public static func curta(_ date: Date, timeZone: TimeZone = fusoPadrao) -> String {
        date.formatted(style(timeZone).day(.twoDigits).month(.twoDigits))
    }

    private static func style(_ timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(locale: .ptBR, calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
    }
}

/// Dinheiro (sempre recebido em centavos, como no contrato).
public enum FormatoDinheiro {
    /// Visual compacto: "R$ 950", "R$ 112 mil", "R$ 8,4 mi", "R$ 1,2 bi".
    public static func compacto(centavos: Int) -> String {
        let escalado = escalar(centavos: centavos)
        let numero = numero(escalado.valor, casas: escalado.casas)
        let texto = switch escalado.escala {
        case .unidade: L10n.tr("dinheiro.compacto.unidade \(numero)")
        case .mil: L10n.tr("dinheiro.compacto.mil \(numero)")
        case .milhao: L10n.tr("dinheiro.compacto.milhao \(numero)")
        case .bilhao: L10n.tr("dinheiro.compacto.bilhao \(numero)")
        }
        return centavos < 0 ? L10n.tr("dinheiro.negativo \(texto)") : texto
    }

    /// Para o leitor de tela: "950 reais", "112 mil reais", "1 milhão de reais", "8,4 milhões de reais".
    public static func porExtenso(centavos: Int) -> String {
        let magnitude = centavos.magnitude
        let texto: String
        if magnitude > 0, magnitude < 100 {
            let quantidade = Int(magnitude)
            texto = L10n.tr("dinheiro.extenso.centavos \(quantidade)")
        } else {
            let escalado = escalar(centavos: centavos)
            let numero = numero(escalado.valor, casas: escalado.casas)
            let singular = escalado.valor < 2
            texto = switch escalado.escala {
            case .unidade: escalado.valor == 1 ? L10n.tr("dinheiro.extenso.real.um \(numero)") : L10n.tr("dinheiro.extenso.real.varios \(numero)")
            case .mil: L10n.tr("dinheiro.extenso.mil \(numero)")
            case .milhao: singular ? L10n.tr("dinheiro.extenso.milhao.um \(numero)") : L10n.tr("dinheiro.extenso.milhao.varios \(numero)")
            case .bilhao: singular ? L10n.tr("dinheiro.extenso.bilhao.um \(numero)") : L10n.tr("dinheiro.extenso.bilhao.varios \(numero)")
            }
        }
        return centavos < 0 ? L10n.tr("dinheiro.extenso.negativo \(texto)") : texto
    }

    /// Valor completo com centavos: "R$ 112.340,18" (visual, card de dados).
    public static func completo(centavos: Int) -> String {
        let reais = Decimal(centavos.magnitude) / 100
        let numero = reais.formatted(Decimal.FormatStyle(locale: .ptBR).precision(.fractionLength(2)))
        let texto = L10n.tr("dinheiro.compacto.unidade \(numero)")
        return centavos < 0 ? L10n.tr("dinheiro.negativo \(texto)") : texto
    }

    // MARK: - Destaque (bloco `valor_destaque` do post)

    /// A partir daqui (R$ 100 mil) o destaque fica compacto; abaixo, o valor vai inteiro.
    static let limiteDestaqueCompacto = 10_000_000

    /// Visual do destaque do post: "R$ 12.900" abaixo de R$ 100 mil (sem arredondar); "R$ 112 mil",
    /// "R$ 8,4 mi" a partir daí. Os stat cards seguem com `compacto`.
    public static func destaque(centavos: Int) -> String {
        guard centavos.magnitude < limiteDestaqueCompacto else { return compacto(centavos: centavos) }
        let texto = L10n.tr("dinheiro.compacto.unidade \(numeroInteiro(centavos: centavos))")
        return centavos < 0 ? L10n.tr("dinheiro.negativo \(texto)") : texto
    }

    /// Para o leitor de tela, no mesmo critério do `destaque`: "12.900 reais", "112 mil reais".
    public static func destaquePorExtenso(centavos: Int) -> String {
        let magnitude = centavos.magnitude
        guard magnitude >= 100, magnitude < limiteDestaqueCompacto else { return porExtenso(centavos: centavos) }
        let numero = numeroInteiro(centavos: centavos)
        let texto = magnitude == 100 ? L10n.tr("dinheiro.extenso.real.um \(numero)") : L10n.tr("dinheiro.extenso.real.varios \(numero)")
        return centavos < 0 ? L10n.tr("dinheiro.extenso.negativo \(texto)") : texto
    }

    /// "12.900" (ponto de milhar); "12.900,50" só quando há centavos.
    private static func numeroInteiro(centavos: Int) -> String {
        let reais = Decimal(centavos.magnitude) / 100
        let casas = centavos.magnitude % 100 == 0 ? 0 : 2
        return reais.formatted(Decimal.FormatStyle(locale: .ptBR).precision(.fractionLength(casas)))
    }

    // MARK: - Escala

    enum Escala: Sendable, Equatable { case unidade, mil, milhao, bilhao }

    struct Escalado: Equatable {
        let valor: Decimal
        let escala: Escala
        let casas: Int
    }

    /// Escolhe a escala e arredonda (meio para cima). Se o arredondamento chega a 1000, sobe de escala
    /// ("999,96 mil" vira "1 milhão", nunca "1.000 mil").
    static func escalar(centavos: Int) -> Escalado {
        let reais = Decimal(centavos.magnitude) / 100
        let degraus: [(Escala, Decimal)] = [(.bilhao, 1_000_000_000), (.milhao, 1_000_000), (.mil, 1_000), (.unidade, 1)]
        guard let inicio = degraus.firstIndex(where: { reais >= $0.1 }) else {
            return Escalado(valor: arredondar(reais, casas: 0), escala: .unidade, casas: 0)
        }
        let escalado = escalar(reais, degrau: degraus[inicio])
        if escalado.valor >= 1000, inicio > 0 {
            return escalar(reais, degrau: degraus[inicio - 1])
        }
        return escalado
    }

    private static func escalar(_ reais: Decimal, degrau: (escala: Escala, divisor: Decimal)) -> Escalado {
        let bruto = reais / degrau.divisor
        let casas = casasDecimais(degrau.escala, bruto)
        return Escalado(valor: arredondar(bruto, casas: casas), escala: degrau.escala, casas: casas)
    }

    /// Uma casa em milhão/bilhão e em "mil" abaixo de 10 mil ("8,4 mil"); inteiro no resto.
    private static func casasDecimais(_ escala: Escala, _ valor: Decimal) -> Int {
        switch escala {
        case .unidade: 0
        case .mil: valor < 10 ? 1 : 0
        case .milhao, .bilhao: 1
        }
    }

    private static func arredondar(_ valor: Decimal, casas: Int) -> Decimal {
        var entrada = valor
        var saida = Decimal()
        NSDecimalRound(&saida, &entrada, casas, .plain)
        return saida
    }

    /// "8,4", "112", "1.240" (vírgula decimal, ponto de milhar; sem ",0").
    private static func numero(_ valor: Decimal, casas: Int) -> String {
        valor.formatted(Decimal.FormatStyle(locale: .ptBR).precision(.fractionLength(0...casas)))
    }
}

/// Presença nas últimas sessões.
public enum FormatoPresenca {
    /// Visual: "18/20".
    public static func fracao(_ presencas: [Bool]) -> String {
        "\(presencas.filter { $0 }.count)/\(presencas.count)"
    }

    /// Resumo para o leitor de tela: "Presente em 18 das últimas 20 sessões; faltou na 6ª e na 15ª".
    /// - Parameter presencas: da sessão mais antiga para a mais recente (`true` = presente).
    public static func resumo(_ presencas: [Bool]) -> String {
        let total = presencas.count
        let presentes = presencas.filter { $0 }.count
        guard total > 0 else { return L10n.tr("presenca.resumo.vazio") }
        if presentes == total { return L10n.tr("presenca.resumo.todas \(total)") }
        if presentes == 0 { return L10n.tr("presenca.resumo.nenhuma \(total)") }

        let faltas = presencas.enumerated().filter { !$0.element }.map { $0.offset + 1 }
        let parcial = L10n.tr("presenca.resumo.parcial \(presentes) \(total)")
        let detalhe: String
        if faltas.count <= limiteDeFaltasListadas {
            let itens = faltas.map { L10n.tr("presenca.falta.sessao \($0)") }
            let lista = listFormatter.string(from: itens) ?? itens.joined(separator: ", ")
            detalhe = L10n.tr("presenca.resumo.faltou.lista \(lista)")
        } else {
            detalhe = L10n.tr("presenca.resumo.faltou.contagem \(faltas.count)")
        }
        return L10n.tr("presenca.resumo.composto \(parcial) \(detalhe)")
    }

    /// Acima disso, o resumo diz quantas faltas, não quais (a frase fica longa demais para ouvir).
    static let limiteDeFaltasListadas = 5

    private static var listFormatter: ListFormatter {
        let formatter = ListFormatter()
        formatter.locale = .ptBR
        return formatter
    }
}
