import PoloCore
import SwiftUI
import WebKit

/// De inlogpagina van Volkswagen zelf. De app leest niet mee met wat je typt en neemt alleen de sessie over.
struct PortalLogin: View {
    @Environment(\.dismiss) private var dismiss
    let done: ([PortalSession.Cookie]) -> Void
    @State private var host: String?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            PortalPage(host: $host, failed: $failed) { cookies in
                done(cookies)
                dismiss()
            }
            .ignoresSafeArea(edges: .bottom)
            .overlay {
                if failed {
                    ContentUnavailableView("De pagina opent niet", systemImage: "wifi.slash", description: Text("Controleer je internet en probeer het opnieuw."))
                        .background(Color.night)
                }
            }
            .navigationTitle("Inloggen")
            // Zo zie je altijd op wiens pagina je typt.
            .navigationSubtitle(host ?? "Laden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Sluit", systemImage: "xmark") { dismiss() } }
            }
        }
        .interactiveDismissDisabled()
    }

    /// Bij uitloggen verdwijnt ook wat de website van Volkswagen in de app bewaarde.
    static func clearWebsite() async {
        let store = WKWebsiteDataStore.default(), types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, for: await store.dataRecords(ofTypes: types))
    }
}

private struct PortalPage: UIViewRepresentable {
    @Binding var host: String?
    @Binding var failed: Bool
    let done: ([PortalSession.Cookie]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        context.coordinator.start(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        private let page: PortalPage
        private weak var view: WKWebView?
        private var isReady = false
        private var isDone = false

        init(_ page: PortalPage) { self.page = page }

        func start(_ view: WKWebView) {
            self.view = view
            let store = view.configuration.websiteDataStore.httpCookieStore
            Task {
                // Een verlopen sessie van de vorige keer mag niet voor een nieuwe worden aangezien.
                for cookie in await store.allCookies() where cookie.name == PortalAccess.sessionCookie && Self.belongs(cookie) {
                    await store.deleteCookie(cookie)
                }
                isReady = true
                store.add(self)
                view.load(URLRequest(url: PortalAccess.loginPage))
            }
        }

        private static func belongs(_ cookie: HTTPCookie) -> Bool {
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return PortalAccess.host == domain || PortalAccess.host.hasSuffix("." + domain)
        }

        /// Klaar zodra je terug bent op het portaal en daar bent ingelogd.
        private func check() {
            guard isReady, !isDone, let view, view.url?.host() == PortalAccess.host else { return }
            Task {
                let cookies = await view.configuration.websiteDataStore.httpCookieStore.allCookies().filter(Self.belongs).map(PortalSession.Cookie.init)
                guard !isDone, PortalSession(cookies: cookies, since: Date()).isValid(at: Date()) else { return }
                isDone = true
                page.done(cookies)
            }
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) { check() }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            page.host = webView.url?.host()
            page.failed = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { check() }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            // Een afgebroken stap hoort bij het doorsturen naar de volgende pagina.
            if let error = error as? URLError, error.code != .cancelled { page.failed = true }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            ["https", "about"].contains(navigationAction.request.url?.scheme ?? "") ? .allow : .cancel
        }

        /// Een link naar een nieuw venster opent gewoon hier.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            webView.load(navigationAction.request)
            return nil
        }
    }
}
