import Foundation

/// De adressen en antwoorden van het EU Data Act-portaal, zoals de website ze zelf gebruikt.
/// Er is geen officiële beschrijving, dus elk antwoord wordt ruim gelezen.
public enum PortalAccess {
    public static let host = "eu-data-act.vwgroup-datahub.com"
    public static let base = URL(string: "https://\(host)")!
    public static let loginPage = URL(string: "https://\(host)/de/en/login.html")!
    /// Zonder dit koekje ben je niet ingelogd.
    public static let sessionCookie = "access_token"
    /// Zo vaak zet het portaal hooguit iets nieuws klaar.
    public static let interval: TimeInterval = 15 * 60
    /// Hooguit zoveel bestanden per keer, om het portaal te ontzien.
    public static let maxFiles = 10

    public static let vehicles = base.appending(path: "proxy_api/consent/me/vehicles")
        .appending(queryItems: [URLQueryItem(name: "viewPosition", value: "FRONT_LEFT")])

    /// `partial` is de doorlopende aanvraag.
    public static func metadata(vin: String) -> URL { base.appending(path: "proxy_api/euda-apim/datarequest/vehicles/\(vin)/metadata/partial") }

    public static func list(vin: String, request: String) -> URL {
        base.appending(path: "proxy_api/euda-apim/datadelivery/vehicles/\(vin)/\(request)/list")
    }

    public static func download(vin: String, request: String) -> URL {
        base.appending(path: "proxy_api/euda-apim/datadelivery/vehicles/\(vin)/\(request)/download")
    }

    public struct File: Equatable, Sendable {
        public var name: String
        /// Jaar tot en met seconde als cijfers, om op volgorde te zetten. Hier zit geen chassisnummer in.
        public var stamp: String

        /// Zo heet een bestand als de auto niets te melden had.
        public var isEmpty: Bool { name.lowercased().hasSuffix("_no_content_found.zip") }
    }

    /// De chassisnummers in een antwoord. Alleen waarden onder een naam met "vin", of anders alles wat erop lijkt.
    public static func vins(in data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { return [] }
        var named: [String] = [], other: [String] = []
        func walk(_ value: Any, key: String, depth: Int) {
            guard depth < 12 else { return }
            if let object = value as? [String: Any] {
                for (name, item) in object.sorted(by: { $0.key < $1.key }) { walk(item, key: name, depth: depth + 1) }
            } else if let list = value as? [Any] {
                for item in list { walk(item, key: key, depth: depth + 1) }
            } else if let text = value as? String, text.range(of: "^[A-HJ-NPR-Z0-9]{17}$", options: .regularExpression) != nil,
                      text.contains(where: \.isNumber), text.contains(where: \.isLetter) {
                if key.lowercased().contains("vin") { named.append(text) } else { other.append(text) }
            }
        }
        walk(json, key: "", depth: 0)
        var seen: Set<String> = []
        return (named.isEmpty ? other : named).filter { seen.insert($0).inserted }
    }

    /// Het nummer van de doorlopende aanvraag. `nil` als die er niet is.
    public static func request(in data: Data) -> String? {
        let json = try? JSONSerialization.jsonObject(with: data)
        let object = json as? [String: Any] ?? (json as? [[String: Any]])?.first
        let value = object?.first { $0.key.lowercased() == "identifier" }?.value
        let text = value as? String ?? (value as? NSNumber)?.stringValue ?? ""
        // Komt in het adres terecht, dus alleen gewone tekens.
        return text.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) == nil || text.contains("..") ? nil : text
    }

    /// De klaarstaande bestanden, oudste eerst. `nil` als het antwoord geen lijst is.
    public static func files(in data: Data) -> [File]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let object = (json as? [String: Any])?.first { $0.key.lowercased() == "files" }?.value
        guard let list = json as? [Any] ?? object as? [Any] else { return nil }
        return list.compactMap { item -> File? in
            guard let item = item as? [String: Any], let name = item["name"] as? String,
                  name.lowercased().hasSuffix(".zip"), !name.contains(where: \.isNewline) else { return nil }
            return File(name: name, stamp: stamp(name) ?? stamp((item["createdOn"] as? String ?? "").filter(\.isNumber)) ?? "")
        }
        .sorted { ($0.stamp, $0.name) < ($1.stamp, $1.name) }
    }

    /// Wat er sinds `last` bij is gekomen, oudste eerst. Staan er heel veel klaar, dan alleen de nieuwste.
    public static func new(_ files: [File], after last: String?) -> [File] {
        let fresh = files.filter { file in last.map { file.stamp > $0 } ?? true }
        return Array(fresh.filter { !$0.isEmpty }.suffix(maxFiles))
    }

    /// Na een mislukte keer, zoals zonder internet, niet meteen weer.
    static let retryInterval: TimeInterval = 5 * 60

    /// Vanzelf ophalen: niet vaker dan het portaal iets klaarzet.
    public static func isDue(last: Date?, blockedUntil: Date?, lastTry: Date? = nil, now: Date) -> Bool {
        if let blockedUntil, blockedUntil > now { return false }
        // Ook hier houdt een tijd in de toekomst niets tegen.
        if let lastTry, lastTry <= now, now.timeIntervalSince(lastTry) < retryInterval { return false }
        guard let last else { return true }
        // Een tijd in de toekomst, na het verzetten van de klok, houdt niets tegen.
        return now.timeIntervalSince(last) >= interval || last > now
    }

    /// Na een rit staat de meting van aankomst er vaak pas later. Wanneer de app dan weer kijkt,
    /// of `nil` als die meting binnen is of na drie uur niet meer komt.
    public static func nextCheck(afterTrip end: Date, newestReading: Date?, now: Date) -> Date? {
        if let newestReading, newestReading >= end { return nil }
        guard now < end.addingTimeInterval(3 * 3600) else { return nil }
        return max(end, now).addingTimeInterval(20 * 60)
    }

    private static func stamp(_ text: String) -> String? {
        guard let match = text.range(of: #"(?<!\d)20\d{12}|^20\d{12}"#, options: .regularExpression) else { return nil }
        return String(text[match])
    }
}

/// De inlogsessie: alleen de koekjes van het portaal, nooit je wachtwoord.
public struct PortalSession: Codable, Equatable, Sendable {
    public struct Cookie: Codable, Equatable, Sendable {
        public var name: String
        public var value: String
        public var expires: Date?

        public init(name: String, value: String, expires: Date? = nil) {
            (self.name, self.value, self.expires) = (name, value, expires)
        }
    }

    public var cookies: [Cookie]
    public var since: Date

    public init(cookies: [Cookie], since: Date) { (self.cookies, self.since) = (cookies, since) }

    public func isValid(at now: Date) -> Bool {
        live(now).contains { cookie in
            guard cookie.name == PortalAccess.sessionCookie, !cookie.value.isEmpty else { return false }
            // Een minuut eerder al niet meer: het ophalen duurt even.
            return Self.expiry(ofToken: cookie.value).map { $0 > now.addingTimeInterval(60) } ?? true
        }
    }

    /// Tot wanneer de sleutel volgens zichzelf geldt (`exp` van een JWT). Alleen om op tijd opnieuw in te loggen,
    /// de handtekening controleert het portaal. `nil` als het er niet uit te lezen is.
    static func expiry(ofToken token: String) -> Date? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let seconds = json["exp"] as? NSNumber else { return nil }
        return Date(timeIntervalSince1970: seconds.doubleValue)
    }

    public func header(at now: Date) -> String { live(now).map { "\($0.name)=\($0.value)" }.joined(separator: "; ") }

    /// Het portaal kan een sessie onderweg verlengen of beëindigen.
    public mutating func update(with new: [Cookie]) {
        for cookie in new {
            cookies.removeAll { $0.name == cookie.name }
            cookies.append(cookie)
        }
    }

    private func live(_ now: Date) -> [Cookie] { cookies.filter { cookie in cookie.expires.map { $0 > now } ?? true } }
}
