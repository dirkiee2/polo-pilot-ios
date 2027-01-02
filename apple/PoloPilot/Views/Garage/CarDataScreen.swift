import PoloCore
import SwiftUI
import UniformTypeIdentifiers

/// Proef: gegevens van de auto van het EU Data Act-portaal, zelf opgehaald of uit een ZIP.
/// Je wachtwoord bewaart de app alleen als je het hier zelf invult, in de sleutelhanger.
struct CarDataScreen: View {
    @Environment(TripController.self) private var controller
    @Environment(PortalConnection.self) private var portal
    @State private var sheet: PortalSheet?
    @State private var result: PortalImport.Result?
    @State private var isImporting = false
    @State private var isReading = false
    @State private var messages: [String] = []
    /// Wat er na het kiezen is overgenomen, of waarom niet.
    @State private var report: [String] = []
    /// Wat je bij onderhoud net hebt overgenomen, of waarom dat niet kon.
    @State private var notes: [String: String] = [:]
    @State private var query = ""
    @State private var showsSteps = false
    @State private var isClearing = false

    var body: some View {
        List {
            if !fields.isEmpty { measuredSection }
            connectionSection
            importSection
            resultSection
            if let result, isUnknown(result) { unknown(result) }
            if !fields.isEmpty {
                important(PortalData.values(of: fields))
                allData
                Section { DisclosureGroup("Zo werkt het", isExpanded: $showsSteps) { steps } } footer: { stepsFooter }
            } else {
                Section { steps } header: { Text("Zo werkt het") } footer: { stepsFooter }
            }
            bottomSection
        }
        .nightBackground()
        .navigationTitle("Gegevens van Volkswagen")
        // Eén venster tegelijk: vanuit de velden kun je naar de website.
        .sheet(item: $sheet) { item in
            switch item {
            case .login:
                PortalLoginForm(openWebsite: { sheet = .website }) { Task { await refresh() } }
            case .website:
                PortalLogin { cookies in
                    portal.signIn(cookies)
                    Task { await refresh() }
                }
            }
        }
        #if DEBUG
        .onAppear { if Demo.screen == "autodata-inloggen" { sheet = .login } }
        #endif
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.zip], allowsMultipleSelection: true) { choice in
            if case .success(let urls) = choice, !urls.isEmpty { Task { await load(urls) } }
        }
    }

    private var fields: [PortalField] { controller.portalFields }

    @ViewBuilder private var steps: some View {
        Text("1. Open het portaal van Volkswagen in je browser en log daar in.")
        Text("2. Bevestig dat jij de auto gebruikt en vraag de gegevens doorlopend aan, met een kwartier als interval.")
        Text("3. Wacht tot er bestanden klaarstaan. Dat kan even duren.")
        Text("4. Log op dit scherm in. De app haalt nieuwe bestanden dan zelf op.")
        Text("5. Liever niet? Download een ZIP en kies die hier. Meer tegelijk mag ook.")
        if let url = URL(string: "https://eu-data-act.vwgroup-datahub.com/de/en/eu-data-act.html") {
            Link("Naar het portaal", destination: url)
        }
    }

    private var stepsFooter: some View {
        Text("Dit is een proef. Niet elke auto levert gegevens. De app bewaart je chassisnummer niet. Je wachtwoord alleen als je het hier invult, versleuteld in de sleutelhanger.")
    }

    private var measuredSection: some View {
        let newest = fields.compactMap(\.measuredAt).max()
        return Section {
            Text(newest.map { "Laatst gemeten op \(Dutch.day($0)) om \(Dutch.clock($0))" } ?? "Meetmoment onbekend")
                .font(.headline)
        }
    }

    private var connectionSection: some View {
        Section {
            if portal.isConnected {
                Button("Ververs", systemImage: "arrow.clockwise") { Task { await refresh() } }.disabled(portal.isBusy)
                if portal.isBusy { ProgressView("Ophalen") }
                LabeledContent("Laatst gekeken", value: portal.lastChecked.map(Self.moment) ?? "Nog niet")
                if let date = PortalData.values(of: fields).odometer?.measuredAt {
                    LabeledContent("Kilometerstand van", value: Self.moment(date))
                }
                if portal.hasLogin {
                    LabeledContent("Inloggen", value: "Automatisch")
                } else if let session = portal.session {
                    LabeledContent("Ingelogd sinds", value: Self.moment(session.since))
                }
                if portal.account == .needsUser {
                    Button("Log in op de website", systemImage: "safari") { sheet = .website }
                }
                Button("Log uit", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    portal.signOut()
                    Task { await PortalLogin.clearWebsite() }
                }
                .disabled(portal.isBusy)
            } else {
                if let ended = portal.endedSession {
                    Text("Volkswagen heeft je uitgelogd. Je logde in op \(Self.moment(ended.start)) en het werkte tot \(Self.moment(ended.end)).")
                        .font(.subheadline).foregroundStyle(Color.warning)
                }
                Button(portal.endedSession == nil ? "Log in bij Volkswagen" : "Log opnieuw in", systemImage: "person.crop.circle") { sheet = .login }
            }
            if let account = portal.account { Text(account.text).font(.subheadline).foregroundStyle(Color.warning) }
            if let message = portal.message { Text(message).font(.subheadline) }
        } header: {
            Text("Automatisch ophalen (proef)")
        } footer: {
            Text(connectionFooter)
        }
    }

    private var connectionFooter: String {
        guard portal.isConnected else { return "Met je e-mailadres en wachtwoord logt de app zelf weer in, ook tijdens een rit." }
        let fetches = "De app kijkt als je hem opent, elk kwartier tijdens een rit en nog eens na de rit. Dat laatste moment bepaalt iOS. Je auto lijkt zijn stand vooral rond starten en stoppen door te geven. Onderweg telt de app de GPS-kilometers erbij op."
        return portal.hasLogin ? fetches : fetches + " Na ongeveer een uur moet je opnieuw inloggen."
    }

    /// Wat het laatste ophalen of kiezen opleverde.
    @ViewBuilder private var resultSection: some View {
        if !messages.isEmpty || !report.isEmpty {
            Section {
                ForEach(messages, id: \.self) { Text($0).foregroundStyle(Color.warning) }
                ForEach(report, id: \.self) { Text($0).font(.subheadline) }
            } header: {
                Text("Ingelezen")
            }
        }
    }

    private static func moment(_ date: Date) -> String { "\(Dutch.day(date)), \(Dutch.clock(date))" }

    private func refresh() async {
        (result, messages, report, notes) = (nil, [], [], [:])
        if let update = await portal.refresh(into: controller, automatic: false) { show(update.result, update.outcome, news: update.news) }
    }

    private func show(_ found: PortalImport.Result, _ outcome: TripController.PortalOutcome?, news: CarData.News? = nil) {
        result = found
        messages = Self.messages(for: found)
        guard let outcome else { return }
        report = !found.values.isEmpty ? summary(outcome, values: found.values, news: news)
            : outcome.stored ? ["Er zijn alleen overige gegevens toegevoegd. Kilometerstand, tank en onderhoud zaten er niet in."]
            : ["De gegevens bewaren lukt niet."]
    }

    private var importSection: some View {
        Section {
            Button("Kies ZIP-bestanden", systemImage: "doc.zipper") { isImporting = true }.disabled(isReading)
            if isReading { ProgressView("Lezen") }
        } footer: {
            Text("Kilometerstand en tankinhoud neemt de app meteen over. Onderhoud alleen als je op Neem over tikt.")
        }
    }

    private func important(_ values: CarData) -> some View {
        Section {
            row("Kilometerstand", values.odometer.map { "\(Dutch.number(Double($0.value))) km" }, values.odometer?.measuredAt)
            row("Tankinhoud", values.fuelPercent.map { "\($0.value)%" }, values.fuelPercent?.measuredAt)
            // Niet elke auto levert dit. Zonder waarde schat de app het bereik zelf.
            if values.rangeKm != nil { row("Bereik", values.rangeKm.map { "\(Dutch.number(Double($0.value))) km" }, values.rangeKm?.measuredAt) }
            serviceRow("Inspectiebeurt", km: values.inspectionKm, days: values.inspectionDays, values: values)
            serviceRow("Olie verversen", km: values.oilKm, days: values.oilDays, values: values)
            upcomingRow(values.upcomingService(calendar: .current))
        } header: {
            Text("Belangrijk")
        }
    }

    private func serviceRow(_ title: String, km: CarData.Reading?, days: CarData.Reading?, values: CarData) -> some View {
        let plan = values.nextService(km: km, days: days, calendar: .current)
        let left = [km.map { PortalData.left($0.value, "km") },
                    days.map { PortalData.left($0.value, $0.value.magnitude == 1 ? "dag" : "dagen") }].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 8) {
            row(title, left.isEmpty ? nil : left.joined(separator: " · "), km?.measuredAt ?? days?.measuredAt)
            if plan != ServicePlan() {
                let parts = [plan.km.map { "bij \(Dutch.number(Double($0))) km" }, plan.date.map { "op \(Dutch.day($0))" }].compactMap { $0 }
                Text("Dan: \(parts.joined(separator: " of "))").font(.subheadline)
            }
        }
    }

    /// Eén knop, voor wat van inspectie en olie het eerst komt.
    @ViewBuilder private func upcomingRow(_ plan: ServicePlan) -> some View {
        if plan != ServicePlan() {
            VStack(alignment: .leading, spacing: 8) {
                let parts = [plan.km.map { "bij \(Dutch.number(Double($0))) km" }, plan.date.map { "op \(Dutch.day($0))" }].compactMap { $0 }
                Text("Eerstvolgende beurt: \(parts.joined(separator: " of "))").font(.subheadline.weight(.semibold))
                adopt("beurt") { controller.adoptService(plan) ? "Overgenomen als volgende beurt." : "Bewaren lukt niet." }
            }
        }
    }

    /// Zonder waarde staat er dat het onbekend is.
    private func row(_ title: String, _ value: String?, _ measuredAt: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title, value: value ?? "Onbekend")
            if value != nil {
                Text(measuredAt.map { "Gemeten op \(Dutch.day($0)) om \(Dutch.clock($0))" } ?? "Meetmoment onbekend")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var allData: some View {
        let groups = PortalData.grouped(fields, query: query)
        let miles = PortalData.usesMiles(fields)
        let newest = fields.compactMap(\.measuredAt).max()
        Section {
            if fields.count > 20 {
                TextField("Zoek in de gegevens", text: $query).autocorrectionDisabled()
            }
            if groups.isEmpty { Text("Niets gevonden.").foregroundStyle(Color.muted) }
        } header: {
            Text("Alle gegevens")
        } footer: {
            Text("Je chassisnummer, je account en andere lange codes laat de app weg.")
        }
        ForEach(groups, id: \.group) { group in
            Section {
                ForEach(group.fields) { fieldRow($0, miles: miles, newest: newest) }
            } header: {
                Text(group.group.rawValue)
            }
        }
    }

    private func fieldRow(_ field: PortalField, miles: Bool, newest: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(PortalData.title(field.name), value: PortalData.display(field, miles: miles))
            if PortalData.knownTitle(field.name) == nil {
                // Sommige gegevens heten alleen "value". Dan zegt het nummer meer.
                Text(field.name == "value" ? field.key ?? field.name : field.name).font(.caption2.monospaced()).foregroundStyle(Color.muted)
            }
            // Alleen als dit gegeven duidelijk ouder is dan de rest.
            if let date = field.measuredAt, let newest, newest.timeIntervalSince(date) > 86_400 {
                Text("Gemeten op \(Dutch.day(date))").font(.caption).foregroundStyle(Color.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func adopt(_ key: String, _ action: @escaping () -> String) -> some View {
        if let note = notes[key] {
            Text(note).font(.subheadline)
        } else {
            Button("Neem over") { notes[key] = action() }
                // Zonder stijl reageert de hele regel van de lijst.
                .buttonStyle(.borderless)
        }
    }

    @ViewBuilder private var bottomSection: some View {
        // Bij een onbekend bestand staat de deelknop al bovenaan.
        let isKnown = result.map { !isUnknown($0) }
        if isKnown == true || !fields.isEmpty {
            Section {
                if isKnown != false {
                    ShareLink(item: result.map { names($0) } ?? storedNames) { Label("Deel de veldnamen", systemImage: "square.and.arrow.up") }
                }
                if !fields.isEmpty {
                    Button("Wis deze gegevens", systemImage: "trash", role: .destructive) { isClearing = true }
                        .confirmationDialog("Gegevens van Volkswagen wissen?", isPresented: $isClearing, titleVisibility: .visible) {
                            Button("Wis", role: .destructive) { clear() }
                        } message: {
                            Text("De kilometerstand en tankinhoud die al zijn overgenomen, blijven bij je auto staan.")
                        }
                }
            } footer: {
                Text("Delen geeft alleen namen, geen waarden.")
            }
        }
    }

    private var storedNames: String {
        (["Velden:"] + Set(fields.map { PortalData.redacted($0.name) }).sorted()).joined(separator: "\n")
    }

    private func clear() {
        controller.clearPortalData()
        portal.forgetFiles()
        (result, messages, report, notes, query) = (nil, [], [], [:], "")
    }

    private func names(_ result: PortalImport.Result) -> String {
        (["Bestanden:"] + result.files + ["Velden:"] + result.fields).joined(separator: "\n")
    }

    /// Er stond iets in de bestanden, maar de app herkent er niets van.
    private func isUnknown(_ result: PortalImport.Result) -> Bool {
        !result.differentCars && result.values.isEmpty && result.measurements.isEmpty && result.total > result.empty + result.unreadable + result.tooLarge
    }

    private func unknown(_ result: PortalImport.Result) -> some View {
        let names = names(result)
        return Section {
            Text("De app herkent in dit bestand niets. Er is niets veranderd.")
            ShareLink(item: names) { Label("Deel de namen", systemImage: "square.and.arrow.up") }
            Text(names).font(.caption.monospaced()).textSelection(.enabled)
        } header: {
            Text("Onbekend bestand")
        } footer: {
            Text("Dit zijn alleen namen, geen waarden. Geef ze door, dan kan de app het leren lezen.")
        }
    }

    /// Per onderdeel wat er is gebeurd, of waarom niet.
    /// `news` alleen na zelf ophalen: dan herhaalt een bestand vaak wat de app al had.
    private func summary(_ outcome: TripController.PortalOutcome, values: CarData, news: CarData.News?) -> [String] {
        let same = "Geen nieuwere meting."
        let odometer = outcome.odometer.map { news?.odometer == false && $0 != .failed ? same : note(for: $0) } ?? (values.odometer == nil ? "Niet in deze bestanden." : "Niet overgenomen: het meetmoment ontbreekt.")
        let fuel = outcome.fuel.map { news?.fuel == false && $0 != .failed ? same : note(for: $0) } ?? (values.fuelPercent == nil && values.rangeKm == nil
            ? "Niet in deze bestanden." : "Niet overgenomen: het meetmoment ontbreekt.")
        return (outcome.stored ? [] : ["De gegevens bewaren lukt niet."]) + ["Kilometerstand: \(odometer)", "Tank en bereik: \(fuel)"]
    }

    private func note(for outcome: TripController.Adoption) -> String {
        switch outcome {
        case .adopted: "Overgenomen."
        case .lower(let known): "Niet overgenomen: je noteerde al \(Dutch.number(Double(known))) km."
        case .older: "Niet overgenomen: je hebt na deze meting al een stand genoteerd."
        case .failed: "Bewaren lukt niet."
        }
    }

    private func note(for outcome: TripController.FuelAdoption) -> String {
        switch outcome {
        case .adopted: "Overgenomen."
        case .refuelled(let date): "Niet overgenomen: je hebt na deze meting getankt, op \(Dutch.day(date)) om \(Dutch.clock(date))."
        case .older: "Niet overgenomen: je nam al een nieuwere meting over."
        case .failed: "Bewaren lukt niet."
        }
    }

    private static func messages(for result: PortalImport.Result) -> [String] {
        if result.differentCars { return ["Deze bestanden zijn van verschillende auto's. Er is niets overgenomen."] }
        return PortalData.notices(total: result.total, empty: result.empty, unreadable: result.unreadable, tooLarge: result.tooLarge)
    }

    private func load(_ urls: [URL]) async {
        (result, messages, report, notes) = (nil, [], [], [:])
        isReading = true
        defer { isReading = false }
        do {
            let found = try await Task.detached { try PortalImport.read(urls) }.value
            // Zonder gegevens (leeg, kapot of van twee auto's) verandert er niets.
            let hasData = !found.measurements.isEmpty || !found.values.isEmpty
            show(found, hasData ? controller.importPortal(found.measurements, values: found.values) : nil)
        } catch PortalImport.Failure.tooMany {
            messages = ["Kies hooguit \(PortalImport.maxArchives) bestanden tegelijk."]
        } catch {
            messages = ["Samen zijn deze bestanden te groot. Kies er minder tegelijk."]
        }
    }
}

/// De vensters om in te loggen.
private enum PortalSheet: Identifiable {
    case login, website
    var id: Self { self }
}
