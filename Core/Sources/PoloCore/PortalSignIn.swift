import Foundation

/// De regels om zelf in te loggen zoals de website dat doet: welke adressen mogen, wat een pagina vraagt en wat er
/// verstuurd wordt. Alles wat niet herkend wordt, is iets voor de gebruiker zelf.
public enum PortalSignIn {
    public static let start = URL(string: "https://\(PortalAccess.host)/services/redirect/authentication?brand=VOLKSWAGEN_PASSENGER_CARS&method=login")!
    static let identityHosts: Set = ["identity.vwgroup.io", "group.identity.vwgroup.io"]

    /// Wat alleen jij kunt doen.
    public enum Need: String, Equatable, Sendable { case captcha, code, terms, consent, unknown }

    public enum Page: Equatable, Sendable {
        case send(Form)
        /// Het formulier komt na het versturen terug: e-mailadres of wachtwoord klopt niet.
        case rejected
        case needsUser(Need)
    }

    public struct Field: Equatable, Sendable {
        public var name: String
        public var value: String

        public init(name: String, value: String) { (self.name, self.value) = (name, value) }
    }

    public struct Form: Equatable, Sendable {
        public var action: String?
        public var hidden: [Field]
        public var hasUsername: Bool
        public var hasPassword: Bool

        /// Zonder `action` gaat het formulier naar het adres van de pagina zelf.
        public func url(from page: URL) -> URL? {
            guard let action, !action.isEmpty else { return page }
            return URL(string: action, relativeTo: page)?.absoluteURL
        }

        /// Het wachtwoord gaat alleen mee als de pagina erom vraagt.
        public func body(email: String, password: String) -> Data {
            var fields = hidden.filter { !["username", "password", "action"].contains($0.name) }
            if hasUsername || hidden.contains(where: { $0.name == "username" }) { fields.append(Field(name: "username", value: email)) }
            if hasPassword { fields.append(Field(name: "password", value: password)) }
            fields.append(Field(name: "action", value: "default"))
            return Data(fields.map { "\(encoded($0.name))=\(encoded($0.value))" }.joined(separator: "&").utf8)
        }
    }

    // MARK: - Adressen

    /// Alleen https, de gewone poort en zonder naam of wachtwoord in het adres.
    public static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.port == nil || url.port == 443, url.user() == nil, url.password() == nil,
              let host = url.host()?.lowercased() else { return false }
        return host == PortalAccess.host || identityHosts.contains(host)
    }

    /// Net als een browser: een andere host krijgt alleen te zien van welke site je komt, niet het hele adres.
    public static func referer(from page: URL, to url: URL) -> String {
        page.host() == url.host() ? page.absoluteString : "https://\(page.host() ?? "")/"
    }

    public static func maySendPassword(to url: URL) -> Bool { allows(url) && identityHosts.contains(url.host()?.lowercased() ?? "") }

    /// Het portaal stuurt eerst naar een tussenpagina met het echte adres erin. Die pagina wordt niet opgehaald.
    public static func authorizeURL(_ url: URL) -> URL? {
        var target = url
        if url.host() == PortalAccess.host, url.path().hasSuffix("/redirect.html") {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems
            guard let next = items?.first(where: { $0.name == "redirect" })?.value.flatMap(URL.init(string:)) else { return nil }
            target = next
        }
        return maySendPassword(to: target) ? target : nil
    }

    /// Hier zet het portaal de sessie. Verder hoeft niet.
    public static func isCallback(_ url: URL) -> Bool {
        url.host() == PortalAccess.host && url.path().hasPrefix("/services/callbacklogin")
    }

    /// Alles behalve letters, cijfers en `-._~` van ASCII, dus ook `+`, `&`, `=` en letters met een teken erop.
    public static func encoded(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    /// Steeds langer wachten na een storing, tot een uur.
    public static func backoff(failures: Int) -> TimeInterval {
        Double([5, 10, 20, 40, 60][min(max(failures, 1), 5) - 1]) * 60
    }

    // MARK: - Pagina

    private struct Tag {
        var name: String
        var attributes: [String: String]
    }

    public static func page(_ html: String, url: URL, sentUsername: Bool, sentPassword: Bool) -> Page {
        let path = url.path().lowercased()
        if path.contains("terms") { return .needsUser(.terms) }
        if path.contains("consent") { return .needsUser(.consent) }
        if path.contains("mfa") || path.contains("challenge") { return .needsUser(.code) }
        let tags = tags(in: html)
        // De scripts van de pagina noemen captcha's ook als er geen hoeft. Die zijn al weggelaten.
        if tags.contains(where: { $0.attributes["data-captcha-sitekey"] != nil }) { return .needsUser(.captcha) }

        var forms: [(action: String?, inputs: [Tag])] = [], isOpen = false
        for tag in tags {
            if tag.name == "form", tag.attributes["method"]?.lowercased() == "post" {
                forms.append((tag.attributes["action"], []))
                isOpen = true
            } else if tag.name == "/form" {
                isOpen = false
            } else if tag.name == "input", isOpen {
                forms[forms.count - 1].inputs.append(tag)
            }
        }
        func name(_ tag: Tag) -> String { tag.attributes["name"] ?? "" }
        func type(_ tag: Tag) -> String { tag.attributes["type"]?.lowercased() ?? "text" }
        let found = forms.first { $0.inputs.contains { ["username", "password"].contains(name($0)) } } ?? forms.first
        guard let found else { return .needsUser(.unknown) }
        let visible = found.inputs.filter { !["hidden", "submit", "button", "checkbox"].contains(type($0)) }
        // Ook een verborgen veld: een script vult het pas na de captcha in.
        if found.inputs.contains(where: { name($0).lowercased().contains("captcha") }) { return .needsUser(.captcha) }
        if visible.contains(where: { ["code", "otp"].contains(name($0).lowercased()) }) { return .needsUser(.code) }
        guard visible.allSatisfy({ ["username", "password"].contains(name($0)) }) else { return .needsUser(.unknown) }
        let form = Form(action: found.action,
                        hidden: found.inputs.filter { type($0) == "hidden" && !name($0).isEmpty }
                            .map { Field(name: name($0), value: $0.attributes["value"] ?? "") },
                        hasUsername: visible.contains { name($0) == "username" },
                        hasPassword: visible.contains { name($0) == "password" && type($0) == "password" })
        guard form.hasUsername || form.hasPassword else { return .needsUser(.unknown) }
        // Eén keer per poging het wachtwoord: wat daarna weer om gegevens vraagt, is een weigering.
        if sentPassword || sentUsername && !form.hasPassword { return .rejected }
        return .send(form)
    }

    /// De begin- en eindmarkeringen in volgorde, zonder commentaar, scripts en stijlen.
    private static func tags(in html: String) -> [Tag] {
        let text = html.replacingOccurrences(of: #"(?is)<!--.*?-->|<script\b.*?</script>|<style\b.*?</style>"#, with: " ",
                                             options: .regularExpression)
        let tag = #/<(/?[A-Za-z][A-Za-z0-9-]*)((?:[^<>"']|"[^"]*"|'[^']*')*)>/#
        let attribute = #/([^\s"'=/<>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+)))?/#
        return text.matches(of: tag).map { match in
            var attributes: [String: String] = [:]
            for found in match.2.matches(of: attribute) {
                let value = found.2 ?? found.3 ?? found.4 ?? ""
                attributes[found.1.lowercased()] = decoded(String(value))
            }
            return Tag(name: match.1.lowercased(), attributes: attributes)
        }
    }

    private static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named: [Substring: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"]
        return text.replacing(#/&(#[xX][0-9A-Fa-f]+|#[0-9]+|[a-z]+);/#) { match -> String in
            let entity = match.1
            if let known = named[entity] { return known }
            let isHex = entity.hasPrefix("#x") || entity.hasPrefix("#X")
            guard entity.hasPrefix("#"), let number = UInt32(entity.dropFirst(isHex ? 2 : 1), radix: isHex ? 16 : 10),
                  let scalar = Unicode.Scalar(number) else { return String(match.0) }
            return String(Character(scalar))
        }
    }
}

/// De koekjes van het inloggen, alleen in het geheugen. Elk koekje gaat alleen naar de host waar het van is.
public struct PortalCookieJar: Sendable {
    public struct Cookie: Sendable {
        public var name: String
        public var value: String
        /// Met een punt ervoor geldt het ook voor onderliggende hosts.
        public var domain: String
        public var path: String
        public var expires: Date?

        public init(name: String, value: String, domain: String, path: String = "/", expires: Date? = nil) {
            (self.name, self.value, self.domain, self.path, self.expires) = (name, value, domain, path, expires)
        }
    }

    private var cookies: [Cookie] = []

    public init() {}

    public mutating func store(_ cookie: Cookie, from url: URL, now: Date) {
        var cookie = cookie
        cookie.domain = cookie.domain.lowercased()
        guard let host = url.host()?.lowercased(), Self.covers(cookie.domain, host) else { return }
        cookies.removeAll { $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path }
        if cookie.expires.map({ $0 > now }) ?? true { cookies.append(cookie) }
    }

    /// Wat met een aanvraag naar dit adres mee mag.
    public func cookies(for url: URL, now: Date) -> [Cookie] {
        let path = url.path().isEmpty ? "/" : url.path()
        return cookies(onHost: url.host() ?? "", now: now).filter { cookie in
            path == cookie.path || path.hasPrefix(cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/")
        }
    }

    /// Alles van deze host, op elk pad.
    public func cookies(onHost host: String, now: Date) -> [Cookie] {
        cookies.filter { Self.covers($0.domain, host.lowercased()) && ($0.expires.map { $0 > now } ?? true) }
            .sorted { ($0.name, $0.path) < ($1.name, $1.path) }
    }

    private static func covers(_ domain: String, _ host: String) -> Bool {
        guard domain.hasPrefix(".") else { return domain == host }
        let bare = domain.dropFirst()
        // Een domein zonder punt zou voor een heel achtervoegsel gelden.
        return bare.contains(".") && (host == bare || host.hasSuffix(domain))
    }
}
