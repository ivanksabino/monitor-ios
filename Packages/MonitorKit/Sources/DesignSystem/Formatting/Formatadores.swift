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

    /// Nome do mês em minúscula, como no meio da frase: 3 → "março". Mês fora de 1...12 → "".
    public static func nomeDoMes(_ mes: Int) -> String {
        let nomes = calendarioPtBR.standaloneMonthSymbols
        guard nomes.indices.contains(mes - 1) else { return "" }
        return nomes[mes - 1].lowercased(with: .ptBR)
    }

    /// Nome do mês com inicial maiúscula, no começo de frase ou rótulo: 3 → "Março".
    public static func nomeDoMesInicial(_ mes: Int) -> String {
        let nome = nomeDoMes(mes)
        return nome.prefix(1).uppercased(with: .ptBR) + nome.dropFirst()
    }

    /// Sigla de uma letra do mês (eixo de gráfico): 3 → "M". Visual; o leitor ouve o nome inteiro.
    public static func siglaDoMes(_ mes: Int) -> String {
        nomeDoMesInicial(mes).prefix(1).description
    }

    private static var calendarioPtBR: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.locale = .ptBR
        return calendario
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
        compacto(escalar(centavos: centavos, precisao: .padrao), centavos: centavos)
    }

    /// Para o leitor de tela: "950 reais", "112 mil reais", "1 milhão de reais", "8,4 milhões de reais".
    public static func porExtenso(centavos: Int) -> String {
        porExtenso(centavos: centavos, precisao: .padrao)
    }

    // MARK: - Detalhe (seção Dinheiro, telas/02-dinheiro.md)

    /// Visual com uma casa em "mil" e até duas em milhão/bilhão, sem zeros finais: "R$ 950", "R$ 112,3 mil",
    /// "R$ 154 mil", "R$ 900 mil", "R$ 8,4 mi", "R$ 1,24 mi". Mesma troca de escala do `compacto`
    /// ("999,96 mil" → "R$ 1 mi"). Android: `MonitorFormat.moedaCompactaDetalhe`.
    public static func compactoDetalhe(centavos: Int) -> String {
        compacto(escalar(centavos: centavos, precisao: .detalhe), centavos: centavos)
    }

    /// Para o leitor de tela, no critério do `compactoDetalhe`: "950 reais", "112,3 mil reais",
    /// "8,4 milhões de reais", "1,24 milhão de reais". Android: `MonitorFormat.moedaPorExtensoDetalhe`.
    public static func porExtensoDetalhe(centavos: Int) -> String {
        porExtenso(centavos: centavos, precisao: .detalhe)
    }

    /// Percentual inteiro de `parte` sobre `total`, arredondado meio para cima (`centavos × 100 / total`).
    /// Total zero → 0.
    public static func percentual(_ parte: Int, de total: Int) -> Int {
        guard total > 0 else { return 0 }
        let valor = Decimal(parte) * 100 / Decimal(total)
        return NSDecimalNumber(decimal: arredondar(valor, casas: 0)).intValue
    }

    private static func compacto(_ escalado: Escalado, centavos: Int) -> String {
        let numero = numero(escalado.valor, casas: escalado.casas)
        let texto = switch escalado.escala {
        case .unidade: L10n.tr("dinheiro.compacto.unidade \(numero)")
        case .mil: L10n.tr("dinheiro.compacto.mil \(numero)")
        case .milhao: L10n.tr("dinheiro.compacto.milhao \(numero)")
        case .bilhao: L10n.tr("dinheiro.compacto.bilhao \(numero)")
        }
        return centavos < 0 ? L10n.tr("dinheiro.negativo \(texto)") : texto
    }

    private static func porExtenso(centavos: Int, precisao: Precisao) -> String {
        let magnitude = centavos.magnitude
        let texto: String
        if magnitude > 0, magnitude < 100 {
            let quantidade = Int(magnitude)
            texto = L10n.tr("dinheiro.extenso.centavos \(quantidade)")
        } else {
            let escalado = escalar(centavos: centavos, precisao: precisao)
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
    /// Casas decimais por escala: `padrao` (stat cards, posts) ou `detalhe` (seção Dinheiro).
    enum Precisao: Sendable, Equatable { case padrao, detalhe }

    static func escalar(centavos: Int, precisao: Precisao = .padrao) -> Escalado {
        let reais = Decimal(centavos.magnitude) / 100
        let degraus: [(Escala, Decimal)] = [(.bilhao, 1_000_000_000), (.milhao, 1_000_000), (.mil, 1_000), (.unidade, 1)]
        guard let inicio = degraus.firstIndex(where: { reais >= $0.1 }) else {
            return Escalado(valor: arredondar(reais, casas: 0), escala: .unidade, casas: 0)
        }
        let escalado = escalar(reais, degrau: degraus[inicio], precisao: precisao)
        if escalado.valor >= 1000, inicio > 0 {
            return escalar(reais, degrau: degraus[inicio - 1], precisao: precisao)
        }
        return escalado
    }

    private static func escalar(_ reais: Decimal, degrau: (escala: Escala, divisor: Decimal), precisao: Precisao) -> Escalado {
        let bruto = reais / degrau.divisor
        let casas = casasDecimais(degrau.escala, bruto, precisao: precisao)
        return Escalado(valor: arredondar(bruto, casas: casas), escala: degrau.escala, casas: casas)
    }

    /// `padrao`: uma casa em milhão/bilhão e em "mil" abaixo de 10 mil ("8,4 mil"); inteiro no resto.
    /// `detalhe`: uma casa em "mil" ("112,3 mil") e duas em milhão/bilhão ("1,24 mi"). Zeros finais somem.
    private static func casasDecimais(_ escala: Escala, _ valor: Decimal, precisao: Precisao) -> Int {
        switch (escala, precisao) {
        case (.unidade, _): 0
        case (.mil, .padrao): valor < 10 ? 1 : 0
        case (.mil, .detalhe): 1
        case (.milhao, .padrao), (.bilhao, .padrao): 1
        case (.milhao, .detalhe), (.bilhao, .detalhe): 2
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

/// Presença nos últimos dias com sessão. Nunca diz "faltou": parte das ausências é justificada (D-46).
public enum FormatoPresenca {
    /// Visual: "18/20".
    public static func fracao(_ presencas: [Bool]) -> String {
        "\(presencas.filter { $0 }.count)/\(presencas.count)"
    }

    /// Resumo para o leitor de tela: "Presente em 18 dos últimos 20 dias com sessão; ausente no 6º e no 15º".
    /// - Parameter presencas: do dia com sessão mais antigo para o mais recente (`true` = presente).
    public static func resumo(_ presencas: [Bool]) -> String {
        let total = presencas.count
        let presentes = presencas.filter { $0 }.count
        guard total > 0 else { return L10n.tr("presenca.resumo.vazio") }
        if presentes == total { return L10n.tr("presenca.resumo.todos \(total)") }
        if presentes == 0 { return L10n.tr("presenca.resumo.nenhum \(total)") }

        let ausencias = presencas.enumerated().filter { !$0.element }.map { $0.offset + 1 }
        let parcial = L10n.tr("presenca.resumo.parcial \(presentes) \(total)")
        let detalhe: String
        if ausencias.count <= limiteDeAusenciasListadas {
            let itens = ausencias.map { L10n.tr("presenca.ausente.dia \($0)") }
            let lista = listFormatter.string(from: itens) ?? itens.joined(separator: ", ")
            detalhe = L10n.tr("presenca.resumo.ausente.lista \(lista)")
        } else {
            detalhe = L10n.tr("presenca.resumo.ausente.contagem \(ausencias.count)")
        }
        return L10n.tr("presenca.resumo.composto \(parcial) \(detalhe)")
    }

    /// Acima disso, o resumo diz quantos dias, não quais (a frase fica longa demais para ouvir).
    static let limiteDeAusenciasListadas = 5

    private static var listFormatter: ListFormatter {
        let formatter = ListFormatter()
        formatter.locale = .ptBR
        return formatter
    }
}
