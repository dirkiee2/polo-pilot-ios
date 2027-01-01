import Foundation
import PoloCore
import Testing
@testable import PoloPilot

/// Zelf inloggen tegen een nagebootst Volkswagen. Alle adressen achter de host, gegevens en sleutels zijn verzonnen.
@MainActor
@Suite struct PortalLoginTests {
    private let portalHost = PortalAccess.host
    private let identity = "group.identity.vwgroup.io"
    private let email = "proef@voorbeeld.test"
    private let password = "a+b& c=%é€"
    private let encodedPassword = "a%2Bb%26%20c%3D%25%C3%A9%E2%82%AC"
    private let portal = FakePortal()
    private let memory = MemoryVault()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let planned = Planned()
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let controller: TripController

    init() {
        controller = TripController(store: TripStore(folder: folder),
                                    settings: Settings(defaults: UserDefaults(suiteName: UUID().uuidString)!))
    }

    private func connection() -> PortalConnection {
        let portal = portal, planned = planned
        let connection = PortalConnection(defaults: defaults, vault: memory.vault, transport: { try await portal.answer($0) })
        connection.schedule = { planned.dates.append($0) }
        return connection
    }

    private func storeLogin() { memory.login = try? JSONEncoder().encode(PortalCredentials(email: email, password: password)) }

    private func token(_ lifetime: TimeInterval) -> String {
        let payload = Data("{\"exp\":\(Int(Date().timeIntervalSince1970 + lifetime))}".utf8).base64EncodedString()
        return "kop.\(payload.replacingOccurrences(of: "=", with: "")).teken"
    }

    private func redirect(_ location: String, cookie: String? = nil) -> FakePortal.Answer {
        var headers = ["Location": location]
        headers["Set-Cookie"] = cookie
        return .init(status: 302, headers: headers)
    }

    private var form: FakePortal.Answer {
        let html = """
        <script>var captcha = "data-captcha-sitekey";</script><form method="POST">
        <input type="hidden" name="state" value="abc"><input type="text" name="username"><input type="password" name="password">
        <button type="submit" name="action" value="default">Log in</button></form>
        """
        return .init(headers: ["Content-Type": "text/html"], body: Data(html.utf8))
    }

    /// Het hele verloop, met daarna een portaal zonder nieuwe bestanden.
    private func serveLogin() async {
        let authorize = "https://\(identity)/oidc/v1/authorize?client_id=x"
        await portal.set("GET \(portalHost)/services/redirect/authentication",
                         redirect("https://\(portalHost)/content/euda/de/en/redirect.html?redirect=\(PortalSignIn.encoded(authorize))",
                                  cookie: "login_nonce=n1; Path=/; Secure"))
        await portal.set("GET \(identity)/oidc/v1/authorize", redirect("/u/login?state=abc", cookie: "auth0=a1; Path=/; Secure"))
        await portal.set("GET \(identity)/u/login", form)
        await portal.set("POST \(identity)/u/login", redirect("/authorize/resume?state=abc"))
        await portal.set("GET \(identity)/authorize/resume", redirect("https://\(portalHost)/login?code=c1"))
        await portal.set("GET \(portalHost)/login", redirect("/services/callbacklogin?x=1"))
        await portal.set("GET \(portalHost)/services/callbacklogin",
                         redirect("/de/en/nergens.html", cookie: "access_token=\(token(3600)); Path=/; Secure"))
        await portal.set("/vehicles", "[{\"vin\":\"VERZNNENVAN000001\"}]")
        await portal.set("/metadata/partial", "{\"Identifier\":\"aanvraag-1\"}")
        await portal.set("/list", "[]")
    }

    private func posts() async -> [URLRequest] { await portal.requests.filter { $0.httpMethod == "POST" } }
    private func logins() async -> Int { await portal.count("/services/redirect/authentication") }

    @Test func logtInZoalsDeWebsite() async throws {
        await serveLogin()
        let connection = connection()
        #expect(await connection.logIn(email: email, password: password, into: controller) == nil)
        #expect(connection.hasLogin && connection.session?.isValid(at: Date()) == true && memory.login != nil)

        let requests = await portal.requests
        #expect(requests.map { "\($0.httpMethod ?? "GET") \($0.url?.host() ?? "")\($0.url?.path() ?? "")" } == [
            "GET \(portalHost)/services/redirect/authentication", "GET \(identity)/oidc/v1/authorize", "GET \(identity)/u/login",
            "POST \(identity)/u/login", "GET \(identity)/authorize/resume", "GET \(portalHost)/login",
            "GET \(portalHost)/services/callbacklogin",
        ])
        #expect(requests[0].value(forHTTPHeaderField: "Referer") == "https://\(portalHost)/de/en/login.html")
        let post = requests[3]
        #expect(post.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(post.value(forHTTPHeaderField: "Referer") == "https://\(identity)/u/login?state=abc")
        #expect(post.httpBody.map { String(decoding: $0, as: UTF8.self) }
            == "state=abc&username=proef%40voorbeeld.test&password=\(encodedPassword)&action=default")
        // Het wachtwoord gaat één keer, naar de inloghost, en nergens anders in mee.
        #expect(await posts().count == 1)
        #expect(!requests.contains { "\($0.url!) \($0.allHTTPHeaderFields ?? [:])".contains(encodedPassword) })
        // Elke host krijgt alleen zijn eigen koekjes, en de sessie alleen die van het portaal.
        #expect(requests[3].value(forHTTPHeaderField: "Cookie") == "auth0=a1")
        #expect(requests[5].value(forHTTPHeaderField: "Cookie") == "login_nonce=n1")
        #expect(connection.session?.cookies.map(\.name) == ["access_token", "login_nonce"])
    }

    @Test func logtZelfInAlsDeSessieVoorbijIs() async {
        await serveLogin()
        storeLogin()
        let connection = connection()
        connection.signIn([.init(name: "access_token", value: token(30))])
        await connection.refresh(into: controller, automatic: true)
        let attempts = await logins()
        let asked = await portal.count("/vehicles")
        #expect(attempts == 1 && asked == 1)
        #expect(connection.session?.isValid(at: Date()) == true && connection.lastChecked != nil && connection.endedSession == nil)
    }

    @Test func halverwegeUitgelogdIsEenKeerOpnieuw() async {
        await serveLogin()
        storeLogin()
        let connection = connection()
        connection.signIn([.init(name: "access_token", value: token(3600))])
        await portal.once("/list", .init(status: 401))
        await connection.refresh(into: controller, automatic: false)
        let attempts = await logins()
        let listed = await portal.count("/list")
        #expect(attempts == 1 && listed == 2)
        #expect(connection.session != nil && connection.message?.contains("niets nieuws") == true)

        // Blijft het portaal weigeren, dan houdt het op.
        await portal.set("/vehicles", .init(status: 401))
        await portal.forgetRequests()
        await connection.refresh(into: controller, automatic: false)
        let attemptsAgain = await logins()
        let asked = await portal.count("/vehicles")
        #expect(attemptsAgain == 1 && asked == 2)
        #expect(connection.session == nil && connection.hasLogin && defaults.object(forKey: "portalLoginWait") != nil)
    }

    @Test(arguments: [400, 200])
    func geweigerdDanIsDeInlogWeg(status: Int) async {
        await serveLogin()
        var again = form
        again.status = status
        await portal.set("POST \(identity)/u/login", again)
        storeLogin()
        let connection = connection()
        await connection.refresh(into: controller, automatic: true)
        #expect(memory.login == nil && !connection.hasLogin && connection.account == .rejected && connection.session == nil)
        await connection.refresh(into: controller, automatic: false)
        await self.connection().refresh(into: controller, automatic: true)
        #expect(await posts().count == 1)
        #expect(self.connection().account == .rejected)
    }

    @Test func vraagtHetOmJouDanNietMeerVanzelf() async {
        await serveLogin()
        await portal.set("POST \(identity)/u/login", redirect("/u/mfa-email-challenge?state=abc"))
        await portal.set("GET \(identity)/u/mfa-email-challenge", form)
        storeLogin()
        await connection().refresh(into: controller, automatic: true)
        let restarted = connection()
        #expect(restarted.account == .needsUser && restarted.hasLogin)
        await restarted.refresh(into: controller, automatic: true)
        #expect(await logins() == 1)
        await restarted.refresh(into: controller, automatic: false)
        let attempts = await logins()
        #expect(attempts == 2 && restarted.account == .needsUser)
        restarted.signIn([.init(name: "access_token", value: token(3600))])
        #expect(restarted.account == nil && memory.login != nil)
    }

    @Test(arguments: ["https://kwaad.test/u/login", "http://group.identity.vwgroup.io/u/login",
                      "https://group.identity.vwgroup.io:8443/u/login"])
    func eenVreemdAdresStoptHetInloggen(target: String) async {
        await serveLogin()
        await portal.set("GET \(identity)/oidc/v1/authorize", redirect(target))
        storeLogin()
        let connection = connection()
        await connection.refresh(into: controller, automatic: true)
        let total = await portal.requests.count
        let sent = await posts().isEmpty
        #expect(total == 2 && sent)
        #expect(connection.account == .needsUser)
    }

    @Test func hetFormulierMagNergensAndersHeen() async {
        await serveLogin()
        let html = #"<form method="POST" action="https://kwaad.test/"><input name="username"><input type="password" name="password"></form>"#
        await portal.set("GET \(identity)/u/login", .init(headers: ["Content-Type": "text/html"], body: Data(html.utf8)))
        storeLogin()
        await connection().refresh(into: controller, automatic: true)
        #expect(await posts().isEmpty)
    }

    @Test(arguments: [nil, 500, 429] as [Int?])
    func naEenStoringBlijftDeInlog(status: Int?) async {
        await serveLogin()
        if let status {
            await portal.set("POST \(identity)/u/login", .init(status: status, headers: ["Retry-After": "7200"]))
        } else {
            await portal.goOffline()
        }
        storeLogin()
        let start = Date()
        await connection().refresh(into: controller, automatic: true)
        let restarted = connection()
        #expect(restarted.hasLogin && restarted.account == nil && restarted.message == nil)
        let wait = defaults.object(forKey: "portalLoginWait") as? Date
        let minutes = status == 429 ? 120.0 : 5
        #expect(wait.map { abs($0.timeIntervalSince(start) - minutes * 60) < 30 } == true)
        await restarted.refresh(into: controller, automatic: true)
        #expect(await logins() == 1)
    }

    @Test func bewaarNietsAlsHetInloggenNietLukt() async {
        await serveLogin()
        await portal.set("POST \(identity)/u/login", form)
        let connection = connection()
        let answer = await connection.logIn(email: email, password: password, into: controller)
        #expect(answer == PortalConnection.AccountProblem.rejected.text)
        #expect(memory.login == nil && memory.data == nil && !connection.isConnected)
        await portal.goOffline()
        let offline = await connection.logIn(email: email, password: password, into: controller)
        #expect(offline?.contains("niets bewaard") == true)
        #expect(memory.login == nil)
    }

    @Test func metBewaardeInlogPlantDeAppOokZonderSessie() async {
        await serveLogin()
        storeLogin()
        await portal.goOffline()
        await connection().tripEnded(at: Date(), into: controller)
        #expect(!planned.dates.isEmpty)
    }

    @Test func uitloggenWistAlles() async {
        await serveLogin()
        let connection = connection()
        _ = await connection.logIn(email: email, password: password, into: controller)
        connection.signOut()
        #expect(memory.login == nil && memory.data == nil && !connection.isConnected)
        #expect(!self.connection().isConnected && self.connection().account == nil)
    }

    @Test func nietsGeheimsInDeInstellingenOfHetLogboek() async throws {
        await serveLogin()
        storeLogin()
        await connection().refresh(into: controller, automatic: false)
        await portal.set("POST \(identity)/u/login", form)
        defaults.removeObject(forKey: "portalChecked")
        memory.data = nil
        await connection().refresh(into: controller, automatic: false)
        controller.logbook.flush()
        let log = try String(contentsOf: folder.appending(path: "logboek.txt"), encoding: .utf8)
        #expect(log.contains("zelf ingelogd") && log.contains("geweigerd"))
        let stored = log + "\(defaults.dictionaryRepresentation())"
        for secret in [email, password, encodedPassword, "kop.", "code=", "state=", "<form"] {
            #expect(!stored.contains(secret))
        }
        #expect(!log.contains("https"))
    }
}
