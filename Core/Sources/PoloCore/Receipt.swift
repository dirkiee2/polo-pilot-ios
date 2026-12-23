import Foundation

/// Een stukje herkende tekst met zijn plek op de foto, in delen van 0 tot 1 met de oorsprong linksonder.
public struct TextBox: Equatable, Sendable {
    public var text: String
    public var x: Double
    public var midY: Double
    public var height: Double

    public init(text: String, x: Double, midY: Double, height: Double) {
        self.text = text
        self.x = x
        self.midY = midY
        self.height = height
    }
}

/// Wat er van een tankbon is gelezen. `nil` betekent niet gevonden; er wordt niets bij verzonnen.
public struct Receipt: Equatable, Sendable {
    public enum Field: Sendable { case liters, price, total, date }

    public var liters: Double?
    public var pricePerLiter: Double?
    /// Het bedrag voor de brandstof. Kochten je ook iets in de winkel, dan staat het eindbedrag in `receiptTotal`.
    public var total: Double?
    public var receiptTotal: Double?
    public var date: Date?
    public var station: String?
    /// Gelezen, maar niet na te rekenen of niet eenduidig.
    public var uncertain: Set<Field>

    public init(liters: Double? = nil, pricePerLiter: Double? = nil, total: Double? = nil, receiptTotal: Double? = nil,
                date: Date? = nil, station: String? = nil, uncertain: Set<Field> = []) {
        self.liters = liters
        self.pricePerLiter = pricePerLiter
        self.total = total
        self.receiptTotal = receiptTotal
        self.date = date
        self.station = station
        self.uncertain = uncertain
    }

    public var isEmpty: Bool { liters == nil && total == nil && date == nil && station == nil }
}

/// Leest Nederlandse, Duitse, Oostenrijkse en Belgische tankbonnen.
public enum ReceiptParser {
    /// Speling voor afronden bij liters x literprijs.
    static let tolerance = 0.03
    private static let liters = 1.0...150.0, prices = 0.5...3.5, totals = 2.0...500.0

    /// Zet losse stukjes tekst weer op regels, van boven naar beneden en van links naar rechts.
    public static func rows(_ boxes: [TextBox]) -> [String] {
        var rows: [[TextBox]] = []
        for box in boxes.sorted(by: { $0.midY > $1.midY }) {
            if let first = rows.last?.first, abs(first.midY - box.midY) < 0.5 * min(first.height, box.height) {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
            }
        }
        return rows.map { row in row.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }

    public static func parse(_ lines: [String], now: Date, calendar: Calendar) -> Receipt {
        let upper = lines.map { $0.uppercased().replacingOccurrences(of: "É", with: "E") }
        var numbers: [Number] = []
        var keywordTotals: [Double] = []
        for line in upper {
            let found = Self.numbers(in: line)
            numbers += found
            if matches(line, #"TOTAAL|TOTAL|SUMME|GESAMT|BETRAG|BEDRAG|ZU ZAHLEN|TE BETALEN|PAYER|MONTANT"#),
               !matches(line, #"BTW|MWST|UST\b|TVA|NETTO|KORTING|RABATT|REMISE|SUBTOTA|ZWISCHEN|SPAAR|PUNTEN|TEGOED|%"#),
               let amount = found.last(where: { $0.isAmount && totals.contains($0.value) }) {
                keywordTotals.append(amount.value)
            }
        }
        var receipt = fuel(numbers, keywordTotals: Set(keywordTotals))
        (receipt.date, receipt.uncertain) = date(upper, now: now, calendar: calendar, uncertain: receipt.uncertain)
        receipt.station = station(upper)
        return receipt
    }

    // MARK: - Liters, prijs en bedrag

    private struct Number {
        var value: Double
        var decimals: Int
        var isLiters = false
        var isPrice = false
        var isNegative = false
        var isAmount: Bool { decimals == 2 && !isLiters && !isPrice && !isNegative }
    }

    private static func numbers(in line: String) -> [Number] {
        // Datums, tijden en percentages zijn geen bedragen.
        var text = line
        for pattern in [#"\b\d{4}-\d{2}-\d{2}\b"#, #"\b\d{1,2}[./-]\d{1,2}[./-](\d{4}|\d{2})\b"#,
                        #"\b\d{1,2}:\d{2}(:\d{2})?\b"#, #"\d+([.,]\d+)? ?%"#] {
            text = text.replacingOccurrences(of: pattern, with: " | ", options: .regularExpression)
        }
        let all = text as NSString
        return found(#"(?<![\d.,])(\d{1,4})[.,] ?(\d{2,3})(?![\d]|[.,]\d)"#, in: text).compactMap { match in
            let fraction = all.substring(with: match.range(at: 2))
            guard let value = Double(all.substring(with: match.range(at: 1)) + "." + fraction) else { return nil }
            let before = all.substring(to: match.range.location), after = all.substring(from: match.range.location + match.range.length)
            var number = Number(value: value, decimals: fraction.count)
            number.isPrice = prices.contains(value)
                && (matches(after, #"^ ?(€|EUR)? ?/ ?(L|LTR|LITER)(?![A-Z])"#)
                    || matches(before, #"(/ ?(L|LTR|LITER)|LITERPRIJS|LITERPREIS|(PRIJS|PREIS|PRIX) ?(PER|PRO) ?(L|LTR|LITER))[ :=.]*((€|EUR)[ :]*)?$"#))
            number.isLiters = !number.isPrice && liters.contains(value)
                && (matches(after, #"^ ?(L|LTR|LITER|LITERS|LT)(?![A-Z0-9/])"#)
                    || matches(before, #"(?<![/A-Z])(?<!PER )(LITERS?|LTR|MENGE|VOLUME|HOEVEELHEID|QUANTITE)\b[ :=.]*$"#))
            number.isNegative = matches(before, #"- ?$"#) || matches(after, #"^ ?-"#)
            return number
        }
    }

    private static func fuel(_ numbers: [Number], keywordTotals: Set<Double>) -> Receipt {
        // Eerst: welke drie getallen kloppen met elkaar?
        var hits: [(liters: Double, price: Double, total: Double, score: Int)] = []
        let litersList = numbers.filter { !$0.isPrice && !$0.isNegative && liters.contains($0.value) }
        let priceList = numbers.filter { !$0.isLiters && ($0.isPrice || $0.decimals == 3) && prices.contains($0.value) }
        for l in litersList {
            for p in priceList {
                for a in numbers where a.isAmount && totals.contains(a.value) && abs(l.value * p.value - a.value) <= tolerance {
                    hits.append((l.value, p.value, a.value, (l.isLiters ? 2 : 0) + (p.isPrice ? 1 : 0)))
                }
            }
        }
        if let best = hits.max(by: { ($0.score, $0.total) < ($1.score, $1.total) }) {
            var receipt = Receipt(liters: best.liters, pricePerLiter: best.price, total: best.total)
            // Twee soorten brandstof op een bon: dan is niet zeker welke bij jou hoort.
            if Set(hits.filter { $0.score == best.score }.map { [$0.liters, $0.total] }).count > 1 {
                receipt.uncertain = [.liters, .price, .total]
            }
            // Meer dan de brandstof: er staat ook iets uit de winkel op.
            receipt.receiptTotal = keywordTotals.max().flatMap { $0 - best.total > tolerance ? $0 : nil }
            return receipt
        }
        // Niet na te rekenen: alleen wat eenduidig bij een woord of eenheid staat, en dat heet onzeker.
        func only(_ values: Set<Double>) -> Double? { values.count == 1 ? values.first : nil }
        var receipt = Receipt(liters: only(Set(numbers.filter(\.isLiters).map(\.value))),
                              pricePerLiter: only(Set(numbers.filter(\.isPrice).map(\.value))),
                              total: only(keywordTotals))
        if receipt.liters != nil { receipt.uncertain.insert(.liters) }
        if receipt.pricePerLiter != nil { receipt.uncertain.insert(.price) }
        if receipt.total != nil { receipt.uncertain.insert(.total) }
        return receipt
    }

    // MARK: - Datum en station

    private static func date(_ lines: [String], now: Date, calendar: Calendar,
                             uncertain: Set<Receipt.Field>) -> (Date?, Set<Receipt.Field>) {
        let time = #"(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?![\d])"#
        func clock(_ line: String) -> (Int, Int)? {
            let all = line as NSString, matches = found(time, in: line)
            // Twee tijden op een regel zijn openingstijden.
            guard matches.count == 1, let match = matches.first,
                  let hour = Int(all.substring(with: match.range(at: 1))), let minute = Int(all.substring(with: match.range(at: 2)))
            else { return nil }
            return (hour, minute)
        }
        let earliest = calendar.date(byAdding: .year, value: -2, to: now) ?? .distantPast
        for line in lines {
            let all = line as NSString
            for match in found(#"(?<![\d.,])(?:(\d{4})-(\d{2})-(\d{2})|(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2}))(?![\d])"#, in: line) {
                func part(_ index: Int) -> Int? {
                    match.range(at: index).location == NSNotFound ? nil : Int(all.substring(with: match.range(at: index)))
                }
                guard let year = part(1) ?? part(6), let month = part(2) ?? part(5), let day = part(3) ?? part(4) else { continue }
                let own = clock(line)
                let moment = own ?? lines.lazy.compactMap(clock).first
                let parts = DateComponents(year: year < 100 ? 2000 + year : year, month: month, day: day,
                                           hour: moment?.0 ?? 12, minute: moment?.1 ?? 0)
                guard let date = calendar.date(from: parts), calendar.component(.month, from: date) == month,
                      calendar.component(.day, from: date) == day, date >= earliest,
                      calendar.startOfDay(for: date) <= now else { continue }
                return (min(date, now), moment == nil ? uncertain.union([.date]) : uncertain)
            }
        }
        return (nil, uncertain)
    }

    private static let brands = [
        ("TOTALENERGIES", "TotalEnergies"), ("SHELL", "Shell"), ("ARAL", "Aral"), ("ESSO", "Esso"), ("TEXACO", "Texaco"),
        ("TANGO", "Tango"), ("TINQ", "Tinq"), ("AVIA", "Avia"), ("OMV", "OMV"), ("TAMOIL", "Tamoil"), ("FIREZONE", "Firezone"),
        ("GULF", "Gulf"), ("Q8", "Q8"), ("LUKOIL", "Lukoil"), ("DATS ?24", "DATS 24"), ("G ?& ?V", "G&V"), ("OCTA\\+", "Octa+"),
        ("AGIP", "Agip"), ("ENI", "eni"), ("TURMÖL", "Turmöl"), ("AVANTI", "Avanti"), ("ORLEN", "Orlen"), ("JET", "JET"),
        ("STAR", "star"), ("BP", "BP"), ("TOTAL(?![^0-9]*[0-9])", "Total"),
    ]

    /// Alleen bekende merken, en alleen bovenaan de bon.
    private static func station(_ lines: [String]) -> String? {
        for line in lines.prefix(8) {
            if let brand = brands.first(where: { matches(line, "(?<![A-Z0-9])\($0.0)(?![A-Z0-9])") }) { return brand.1 }
        }
        return nil
    }

    // MARK: - Hulp

    private static func found(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
