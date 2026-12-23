import Foundation

/// Nederlandse notatie, onafhankelijk van de taalinstelling van de telefoon.
public enum Dutch {
    /// Leest `1,899` en `1.899` allebei als 1,899. Voor prijzen, verbruik en afstanden.
    public static func decimal(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard clean.range(of: #"^\d{1,7}(\.\d*)?$"#, options: .regularExpression) != nil else { return nil }
        return Double(clean)
    }

    /// Leest `48.215` en `48 215` als kilometerstand 48215.
    public static func whole(_ text: String) -> Int? {
        let clean = text.filter { !" .\u{00A0}".contains($0) }
        guard !clean.isEmpty, clean.count <= 7, clean.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(clean)
    }

    public static func number(_ value: Double, decimals: Int = 0) -> String {
        let text = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), abs(value))
        let parts = text.split(separator: ".")
        var whole = ""
        for (index, digit) in parts[0].reversed().enumerated() {
            if index > 0, index % 3 == 0 { whole.append(".") }
            whole.append(digit)
        }
        let result = String(whole.reversed()) + (parts.count > 1 ? "," + parts[1] : "")
        let isZero = !text.contains { $0 != "0" && $0 != "." }
        return (value < 0 && !isZero ? "-" : "") + result
    }

    public static func euro(_ value: Double, decimals: Int = 2) -> String { "€ " + number(value, decimals: decimals) }

    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) uur" : "\(minutes / 60) u " + String(format: "%02d", minutes % 60)
    }

    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String { format(date, "HH:mm", timeZone) }
    public static func day(_ date: Date, timeZone: TimeZone = .current) -> String { format(date, "d MMM yyyy", timeZone) }

    static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "nl_NL")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
