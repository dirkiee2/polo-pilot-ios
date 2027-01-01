import Foundation
import Testing
@testable import PoloCore

/// Alle pagina's, adressen en gegevens zijn verzonnen.
private let loginURL = URL(string: "https://group.identity.vwgroup.io/u/login?state=abc")!

private func page(_ form: String, around: String = "") -> String {
    """
    <html><head><script>var providers = ["recaptcha", "data-captcha-sitekey", "<input name='captcha'>"];</script></head>
    <!-- <form method="POST"><input name="code"></form> -->
    <body>\(around)<form method="POST" data-form-primary="true">\(form)</form></body></html>
    """
}

private let state = #"<input type="hidden" name="state" value="a&amp;b &quot;c&quot; &#39;d&#x27;"/>"#
private let button = #"<button type="submit" name="action" value="default">Inloggen</button>"#
private let user = #"<input inputmode='email' name='username' type='text' value=''>"#
private let secret = #"<input class="x > y" required type="password" name="password">"#

private func read(_ html: String, url: URL = loginURL, sentUsername: Bool = false, sentPassword: Bool = false) -> PortalSignIn.Page {
    PortalSignIn.page(html, url: url, sentUsername: sentUsername, sentPassword: sentPassword)
}

private func form(_ html: String) throws -> PortalSignIn.Form {
    guard case .send(let form) = read(html) else { throw CancellationError() }
    return form
}

@Suite struct Inlogpagina {
    @Test func leestHetFormulier() throws {
        let found = try form(page(state + user + secret + button))
        #expect(found.action == nil && found.hasUsername && found.hasPassword)
        #expect(found.hidden == [.init(name: "state", value: #"a&b "c" 'd'"#)])
        let other = try form(#"<FORM action='/u/login/identifier?state=1&amp;x=2' METHOD=post>\#(user)</form>"#)
        #expect(other.action == "/u/login/identifier?state=1&x=2" && other.hasUsername && !other.hasPassword)
        #expect(other.url(from: loginURL)?.absoluteString == "https://group.identity.vwgroup.io/u/login/identifier?state=1&x=2")
        #expect(found.url(from: loginURL) == loginURL)
    }

    @Test func codeertElkTeken() throws {
        let found = try form(page(#"<input type="hidden" name="state" value="s">"# + user + secret + button))
        let body = String(decoding: found.body(email: "jij+auto@voorbeeld.test", password: "a+b&c=d% é€~"), as: UTF8.self)
        #expect(body == "state=s&username=jij%2Bauto%40voorbeeld.test&password=a%2Bb%26c%3Dd%25%20%C3%A9%E2%82%AC~&action=default")
        let first = try form(page(state + user + button))
        #expect(!String(decoding: first.body(email: "a@b.test", password: "geheim"), as: UTF8.self).contains("geheim"))
    }

    @Test func herkentEenFout() {
        #expect(read(page(state + user + secret), sentPassword: true) == .rejected)
        #expect(read(page(state + user), sentPassword: true) == .rejected)
        #expect(read(page(state + user), sentUsername: true) == .rejected)
        // Na het e-mailadres hoort de pagina met het wachtwoord.
        let next = page(state + #"<input type="hidden" name="username" value="a@b.test">"# + secret)
        guard case .send(let form) = read(next, sentUsername: true) else { Issue.record("geen formulier"); return }
        #expect(form.hasPassword)
    }

    @Test(arguments: [
        (page(state + user + secret + #"<input type="text" name="captcha">"#), PortalSignIn.Need.captcha),
        (page(state + user + secret + #"<input type="hidden" name="captcha">"#), .captcha),
        (page(state + user + secret + #"<div data-captcha-sitekey="x"></div>"#), .captcha),
        (page(state + #"<input type="text" name="code">"#), .code),
        (page(state + #"<input type="text" name="iets">"# + user + secret), .unknown),
        (page(state), .unknown),
        ("<html><body>Welkom</body></html>", .unknown),
    ])
    func vraagtOmJou(html: String, need: PortalSignIn.Need) {
        #expect(read(html) == .needsUser(need))
        // Ook na het versturen is dit geen fout wachtwoord.
        #expect(read(html, sentPassword: true) == .needsUser(need))
    }

    @Test(arguments: [("/u/mfa-email-challenge", PortalSignIn.Need.code), ("/signin-service/v1/x/terms-and-conditions", .terms),
                      ("/u/consent", .consent)])
    func herkentDePaginaAanHetAdres(path: String, need: PortalSignIn.Need) {
        let url = URL(string: "https://identity.vwgroup.io\(path)")!
        #expect(read(page(state + user + secret), url: url, sentPassword: true) == .needsUser(need))
    }
}

@Suite struct Inlogadressen {
    @Test(arguments: ["https://eu-data-act.vwgroup-datahub.com/x", "https://identity.vwgroup.io/x",
                      "https://group.identity.vwgroup.io:443/x"])
    func toegestaan(url: String) { #expect(PortalSignIn.allows(URL(string: url)!)) }

    @Test(arguments: ["http://identity.vwgroup.io/x", "https://identity.vwgroup.io:8443/x", "https://a@identity.vwgroup.io/x",
                      "https://:b@identity.vwgroup.io/x", "https://identity.vwgroup.io.kwaad.test/x", "https://vwgroup.io/x",
                      "https://kwaad.test/identity.vwgroup.io"])
    func geweigerd(url: String) { #expect(!PortalSignIn.allows(URL(string: url)!)) }

    @Test func wachtwoordAlleenNaarDeInloghosts() {
        #expect(PortalSignIn.maySendPassword(to: loginURL))
        #expect(!PortalSignIn.maySendPassword(to: URL(string: "https://\(PortalAccess.host)/x")!))
        #expect(!PortalSignIn.maySendPassword(to: URL(string: "http://identity.vwgroup.io/x")!))
    }

    @Test func haaltHetAdresUitDeDoorverwijzing() {
        let target = "https://group.identity.vwgroup.io/oidc/v1/authorize?client_id=x&redirect_uri=https%3A%2F%2Fa.test%2Fb"
        var parts = URLComponents(string: "https://\(PortalAccess.host)/content/euda/de/en/redirect.html")!
        parts.percentEncodedQuery = "redirect=" + PortalSignIn.encoded(target)
        #expect(PortalSignIn.authorizeURL(parts.url!)?.absoluteString == target)
        #expect(PortalSignIn.authorizeURL(URL(string: target)!)?.absoluteString == target)
        parts.percentEncodedQuery = "redirect=" + PortalSignIn.encoded("https://kwaad.test/authorize")
        #expect(PortalSignIn.authorizeURL(parts.url!) == nil)
        #expect(PortalSignIn.authorizeURL(URL(string: "https://\(PortalAccess.host)/anders")!) == nil)
        #expect(PortalSignIn.isCallback(URL(string: "https://\(PortalAccess.host)/services/callbacklogin?a=1")!))
        #expect(!PortalSignIn.isCallback(URL(string: "https://identity.vwgroup.io/services/callbacklogin")!))
        #expect(PortalSignIn.start.absoluteString == "https://\(PortalAccess.host)/services/redirect/authentication?brand=VOLKSWAGEN_PASSENGER_CARS&method=login")
    }

    @Test func wachtSteedsLangerNaEenStoring() {
        #expect((1...7).map { PortalSignIn.backoff(failures: $0) / 60 } == [5, 10, 20, 40, 60, 60, 60])
    }
}

@Suite struct Koekjes {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let portal = URL(string: "https://eu-data-act.vwgroup-datahub.com/services/x")!
    private let group = URL(string: "https://group.identity.vwgroup.io/u/login")!
    private let identity = URL(string: "https://identity.vwgroup.io/u")!

    private func names(_ jar: PortalCookieJar, _ url: URL, after: TimeInterval = 0) -> [String] {
        jar.cookies(for: url, now: now + after).map(\.name)
    }

    @Test func gaanAlleenNaarHunEigenHost() {
        var jar = PortalCookieJar()
        jar.store(.init(name: "p", value: "1", domain: portal.host()!), from: portal, now: now)
        jar.store(.init(name: "g", value: "1", domain: group.host()!), from: group, now: now)
        jar.store(.init(name: "d", value: "1", domain: ".vwgroup.io"), from: group, now: now)
        // Een ander mag geen koekje voor het portaal zetten, en niemand voor een heel achtervoegsel.
        jar.store(.init(name: "vreemd", value: "1", domain: portal.host()!), from: group, now: now)
        jar.store(.init(name: "breed", value: "1", domain: ".io"), from: group, now: now)
        #expect(names(jar, portal) == ["p"])
        #expect(names(jar, group) == ["d", "g"])
        #expect(names(jar, identity) == ["d"])
    }

    @Test func volgenPadEnVerloop() {
        var jar = PortalCookieJar()
        let host = group.host()!
        jar.store(.init(name: "pad", value: "1", domain: host, path: "/u"), from: group, now: now)
        jar.store(.init(name: "ander", value: "1", domain: host, path: "/u/login/diep"), from: group, now: now)
        jar.store(.init(name: "kort", value: "1", domain: host, expires: now + 60), from: group, now: now)
        #expect(names(jar, group) == ["kort", "pad"])
        #expect(names(jar, group, after: 61) == ["pad"])
        #expect(names(jar, URL(string: "https://\(host)/uit")!) == ["kort"])
        #expect(jar.cookies(onHost: host, now: now).map(\.name) == ["ander", "kort", "pad"])
        jar.store(.init(name: "pad", value: "2", domain: host, path: "/u"), from: group, now: now)
        #expect(jar.cookies(for: group, now: now).first { $0.name == "pad" }?.value == "2")
        // Max-Age=0 komt binnen als een tijd die al voorbij is.
        jar.store(.init(name: "pad", value: "", domain: host, path: "/u", expires: now), from: group, now: now)
        #expect(names(jar, group) == ["kort"])
    }
}

@Suite struct Sleutelduur {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func token(_ payload: String) -> String {
        let middle = Data(payload.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        return "kop.\(middle).teken"
    }

    private func session(_ value: String) -> PortalSession {
        PortalSession(cookies: [.init(name: "access_token", value: value)], since: now)
    }

    @Test func verlooptEenMinuutVoorHetEinde() {
        let short = session(token(#"{"exp":1800000600,"sub":"??>"}"#))
        #expect(short.isValid(at: now) && short.isValid(at: now + 539))
        #expect(!short.isValid(at: now + 540) && !short.isValid(at: now + 3600))
    }

    @Test(arguments: ["geheim", "a.b.c", "..", "a.!!!.c", "kop.e30.teken"])
    func onleesbaarTeltAlsGeldig(value: String) { #expect(session(value).isValid(at: now)) }
}

@Suite struct Verwijzer {
    @Test func eenAndereHostZietAlleenDeSite() {
        let other = URL(string: "https://identity.vwgroup.io/x")!, same = URL(string: "https://group.identity.vwgroup.io/y")!
        #expect(PortalSignIn.referer(from: loginURL, to: same) == loginURL.absoluteString)
        #expect(PortalSignIn.referer(from: loginURL, to: other) == "https://group.identity.vwgroup.io/")
    }
}
