import Foundation
import PoloCore

/// Je inloggegevens voor Volkswagen. Staan alleen in de sleutelhanger, en in het geheugen zolang het inloggen duurt.
struct PortalCredentials: Codable, CustomStringConvertible, CustomReflectable {
    var email: String
    var password: String

    // Zo komen ze nooit per ongeluk in een melding of uitvoer van een test.
    var description: String { "PortalCredentials" }
    var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// Logt één keer in zoals de website dat doet. Uit dit verloop komt niets in een fout, logboek of melding: een fout
/// zegt alleen wat voor soort het was, met hooguit het nummer van het antwoord.
struct PortalSignInRunner {
    enum Failure: Error {
        case rejected, needsUser(PortalSignIn.Need), unavailable(status: Int?), tooMany(TimeInterval?)
    }

    let transport: PortalConnection.Transport
    let userAgent: String

    /// De koekjes van het portaal, met de nieuwe sessie.
    func run(_ login: PortalCredentials) async throws -> [PortalSession.Cookie] {
        var jar = PortalCookieJar()
        var url = PortalSignIn.start, referer = PortalAccess.loginPage
        let (_, first) = try await send(url, referer: referer, jar: &jar)
        guard (300..<400).contains(first.statusCode) else { throw failure(first) }
        guard let authorize = location(first, from: url).flatMap(PortalSignIn.authorizeURL) else { throw Failure.needsUser(.unknown) }
        (url, referer) = (authorize, url)

        var body: Data?
        var sentUsername = false, sentPassword = false, redirects = 0
        while true {
            let posted = body != nil
            let (data, response) = try await send(url, referer: referer, body: body, jar: &jar)
            body = nil
            switch response.statusCode {
            case 300..<400:
                // Ook na 307 of 308 gaat er niets opnieuw mee: verder altijd met GET.
                guard let next = location(response, from: url), PortalSignIn.allows(next) else { throw Failure.needsUser(.unknown) }
                redirects += 1
                guard redirects <= 10 else { throw Failure.unavailable(status: response.statusCode) }
                (url, referer) = (next, url)
                if PortalSignIn.isCallback(url) { return try await finish(url, referer: referer, jar: &jar) }
            case 200, 400, 401:
                // Vóór het versturen is alleen een gewone pagina bruikbaar.
                guard response.statusCode == 200 || posted else { throw failure(response) }
                switch PortalSignIn.page(String(decoding: data, as: UTF8.self), url: url, sentUsername: sentUsername, sentPassword: sentPassword) {
                case .rejected: throw Failure.rejected
                case .needsUser(let need): throw Failure.needsUser(need)
                case .send(let form):
                    guard let target = form.url(from: url), PortalSignIn.maySendPassword(to: target) else { throw Failure.needsUser(.unknown) }
                    body = form.body(email: login.email, password: login.password)
                    (sentUsername, sentPassword) = (true, form.hasPassword)
                    (url, referer, redirects) = (target, url, 0)
                }
            case 429, 500...: throw failure(response)
            default: throw Failure.needsUser(.unknown)
            }
        }
    }

    private func finish(_ url: URL, referer: URL, jar: inout PortalCookieJar) async throws -> [PortalSession.Cookie] {
        let (_, response) = try await send(url, referer: referer, jar: &jar)
        // Alleen wat voor het portaal zelf is, niets van de inlogpagina.
        let cookies = jar.cookies(onHost: PortalAccess.host, now: Date()).map { PortalSession.Cookie(name: $0.name, value: $0.value, expires: $0.expires) }
        guard response.statusCode < 400, PortalSession(cookies: cookies, since: Date()).isValid(at: Date()) else { throw failure(response) }
        return cookies
    }

    private func failure(_ response: HTTPURLResponse) -> Failure {
        response.statusCode == 429 ? .tooMany(response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
            : .unavailable(status: response.statusCode)
    }

    private func location(_ response: HTTPURLResponse, from url: URL) -> URL? {
        response.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
    }

    private func send(_ url: URL, referer: URL, body: Data? = nil, jar: inout PortalCookieJar) async throws -> (Data, HTTPURLResponse) {
        // De laatste controle vóór er iets de telefoon verlaat.
        guard PortalSignIn.allows(url), body == nil || PortalSignIn.maySendPassword(to: url) else { throw Failure.needsUser(.unknown) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue(PortalSignIn.referer(from: referer, to: url), forHTTPHeaderField: "Referer")
        let cookies = jar.cookies(for: url, now: Date()).map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        if !cookies.isEmpty { request.setValue(cookies, forHTTPHeaderField: "Cookie") }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let answer: (Data, HTTPURLResponse)
        do {
            answer = try await transport(request)
        } catch {
            // De fout van iOS noemt het hele adres. Die gaat niet verder.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Failure.unavailable(status: nil)
        }
        let fields = answer.1.allHeaderFields as? [String: String] ?? [:]
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
            jar.store(.init(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path, expires: cookie.expiresDate),
                      from: url, now: Date())
        }
        return answer
    }
}
