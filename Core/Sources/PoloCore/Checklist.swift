import Foundation

/// Reischecklist vanuit Nederland voor een personenauto op benzine. Elk punt is opgezocht bij de genoemde bron
/// op de datum in `checkedOn`. Pas je een punt aan, controleer het dan opnieuw en zet de datum bij.
public struct Checklist: Identifiable, Equatable, Sendable {
    public enum Topic: String, CaseIterable, Sendable {
        case toll, zones, winter, gear, special, company

        public var label: String {
            switch self {
            case .toll: "Vignet en tol"
            case .zones: "Milieuzones"
            case .winter: "Winterbanden"
            case .gear: "Verplichte spullen"
            case .special: "Let ook op"
            case .company: "Auto van de zaak"
            }
        }
    }

    public struct Item: Identifiable, Equatable, Sendable {
        public var id: String
        public var topic: Topic
        public var text: String
        /// Zonder bron verwijst het punt naar je eigen werkgever of leasemaatschappij.
        public var sourceName: String?
        public var source: URL?
    }

    public var code: String
    public var name: String
    public var items: [Item]
    public var id: String { code }

    /// De punten van dit land, bij een auto van de zaak aangevuld met wat je zelf moet navragen.
    public func items(companyCar: Bool) -> [Item] {
        guard companyCar else { return items }
        let code = code.lowercased()
        func own(_ key: String, _ text: String) -> Item { Item(id: "\(code)-zaak-\(key)", topic: .company, text: text) }
        return items + [
            own("tankpas", "Werkt je tankpas in \(name), en bij welke tankstations? Vraag dit voor vertrek na."),
            own("dekking", "Vraag je leasemaatschappij of werkgever wat de verzekering van de auto in \(name) dekt."),
            own("pechhulp", "Zoek op hoe je pechhulp van de leasemaatschappij in \(name) werkt en welk nummer je belt."),
        ]
    }

    public static let checkedOn = "23 december 2026"

    private static func item(_ id: String, _ topic: Topic, _ text: String, _ sourceName: String, _ source: String) -> Item {
        Item(id: id, topic: topic, text: text, sourceName: sourceName, source: URL(string: source)!)
    }

    public static let countries: [Checklist] = [germany, austria, switzerland, france, italy, belgium]

    private static let germany = Checklist(code: "DE", name: "Duitsland", items: [
        item("de-tol", .toll, "Met een personenauto betaal je in principe geen tol. Er zijn enkele uitzonderingen.",
             "ANWB", "https://www.anwb.nl/vakantie/duitsland/reisvoorbereiding/verkeersregels"),
        item("de-sticker", .zones, "Voor de meeste milieuzones (Umweltzone) heb je een groene milieusticker op de voorruit nodig. Koop hem voor vertrek.",
             "ANWB", "https://www.anwb.nl/vakantie/duitsland/reisvoorbereiding/milieuzones"),
        item("de-winter", .winter, "Geen vaste periode. Bij gladheid, sneeuw of sneeuwbrij heb je op alle vier de wielen winterbanden nodig met het symbool van een berg met sneeuwvlok. Alleen M+S is niet genoeg.",
             "ADAC", "https://www.adac.de/news/auto-winterreifen-neue-regel-oktober/"),
        item("de-spullen", .gear, "Neem een gevarendriehoek, veiligheidshesje en verbanddoos mee. Of dit voor een Nederlandse auto verplicht is, zeggen de bronnen niet gelijk. Controleer dit zelf.",
             "ANWB", "https://www.anwb.nl/auto/themas/vakantie-met-de-auto/verplichte-bagage"),
        item("de-hulpstrook", .special, "Rijdt het verkeer stapvoets, maak dan ruimte voor hulpdiensten: links helemaal naar links, alle andere rijstroken naar rechts.",
             "ADAC", "https://www.adac.de/der-adac/verein/aktuelles/rettungsgasse-bilden/"),
        item("de-flitsers", .special, "Zet waarschuwingen voor snelheidscontroles uit, ook in je navigatie en in apps zoals Google Maps (StVO § 23 lid 1c). Dat geldt ook voor de telefoon van een passagier. Boete € 75 en 1 punt (ADAC, 2026).",
             "ADAC", "https://www.adac.de/verkehr/recht/verkehrsvorschriften-deutschland/radarwarner/"),
        item("de-e10", .special, "Controleer op de tankklep of in het instructieboekje of je auto E10 mag. RON 95 zegt daar niets over, want E10 heeft dat ook. Weet je het niet, tank dan geen E10.",
             "ADAC", "https://www.adac.de/verkehr/tanken-kraftstoff-antrieb/benzin-und-diesel/e10-tanken/"),
    ])

    private static let austria = Checklist(code: "AT", name: "Oostenrijk", items: [
        item("at-vignet", .toll, "Op autosnelwegen en expreswegen heb je een vignet nodig. Vanaf 2027 is dat alleen digitaal, op je kenteken.",
             "oesterreich.gv.at", "https://www.oesterreich.gv.at/themen/mobilitaet/kfz/10/Vignette-und-Maut/Vignette-fuer-Fahrzeuge-bis-3,5-t.html"),
        item("at-wachttijd", .toll, "Koop je online een vignet voor 2 maanden of 1 jaar, dan geldt het pas na 18 dagen. Voor 1 of 10 dagen geldt het meteen. Prijzen 2027: 1 dag € 9,80, 10 dagen € 13,00, 2 maanden € 32,60, 1 jaar € 108,90.",
             "ADAC", "https://www.adac.de/reise-freizeit/maut-vignette/oesterreich/"),
        item("at-trajecttol", .toll, "Brenner (A13), Tauern (A10), Karawanken (A11), Arlberg (S16) en delen van de Pyhrn (A9) betaal je apart.",
             "oesterreich.gv.at", "https://www.oesterreich.gv.at/themen/mobilitaet/kfz/10/Vignette-und-Maut/Streckenmaut-f%C3%BCr-Fahrzeuge-bis-3,5-t.html"),
        item("at-winter", .winter, "Van 1 november tot en met 15 april bij sneeuw, sneeuwbrij of ijs: winterbanden op alle wielen. Op een dicht sneeuw- of ijsdek mogen in plaats daarvan sneeuwkettingen op de aangedreven wielen.",
             "oesterreich.gv.at", "https://www.oesterreich.gv.at/themen/mobilitaet/kfz/10/2/Seite.063100.html"),
        item("at-spullen", .gear, "Gevarendriehoek, veiligheidshesje en verbanddoos zijn verplicht.",
             "ANWB", "https://www.anwb.nl/vakantie/oostenrijk/reisvoorbereiding/verkeersregels"),
        item("at-e10", .special, "Super 95 is bij bijna elke pomp E10. Controleer op de tankklep of in het instructieboekje of je auto dat mag.",
             "ÖAMTC", "https://www.oeamtc.at/autotouring/auto/e10-das-neue-super-95-58631752"),
        item("at-hulpstrook", .special, "Bij file op een weg met twee of meer rijstroken maak je in het midden ruimte voor hulpdiensten.",
             "ANWB", "https://www.anwb.nl/vakantie/oostenrijk/reisvoorbereiding/verkeersregels"),
    ])

    private static let switzerland = Checklist(code: "CH", name: "Zwitserland", items: [
        item("ch-vignet", .toll, "Voor de autosnelweg heb je een vignet nodig: CHF 40, als sticker of e-vignet (e-vignette.ch). Het vignet voor 2027 geldt van 1 december 2026 tot en met 31 januari 2028.",
             "BAZG (douane)", "https://www.bazg.admin.ch/de/schweizer-autobahnvignette-gebuehr-zwei-arten"),
        item("ch-geneve", .zones, "In Genève geldt bij smog een milieusticker (Stick'AIR). Een Franse Crit'Air telt ook. Controleer dit zelf als je daar rijdt.",
             "Kanton Genève", "https://www.ge.ch/de/stick-air-und-der-differenzierte-verkehr"),
        item("ch-winter", .winter, "Winterbanden zijn niet verplicht. Wel kun je een boete krijgen of aansprakelijk zijn als je op zomerbanden problemen veroorzaakt. Kettingen alleen als een bord dat vraagt.",
             "ANWB", "https://www.anwb.nl/vakantie/zwitserland/reisvoorbereiding/verkeersregels"),
        item("ch-spullen", .gear, "Een gevarendriehoek is verplicht, binnen handbereik en niet in de kofferbak. Een veiligheidshesje wordt sterk aangeraden.",
             "ANWB", "https://www.anwb.nl/vakantie/zwitserland/reisvoorbereiding/verkeersregels"),
        item("ch-flitsers", .special, "Waarschuwingen voor flitspalen en trajectcontroles zijn verboden, in je navigatie en in apps. Zet ze uit of verwijder de app. Een radardetector is ook verboden.",
             "ANWB", "https://www.anwb.nl/vakantie/zwitserland/reisvoorbereiding/verkeersregels"),
        item("ch-licht", .special, "Ook overdag moet je licht aan: dimlicht of dagrijlicht. In tunnels en bij slecht zicht dimlicht.",
             "ANWB", "https://www.anwb.nl/vakantie/zwitserland/reisvoorbereiding/verkeersregels"),
    ])

    private static let france = Checklist(code: "FR", name: "Frankrijk", items: [
        item("fr-tol", .toll, "Veel snelwegen zijn tolwegen. Sommige hebben geen tolpoort, zoals de A13 en A14. Dan betaal je zelf achteraf, vaak binnen 72 uur.",
             "ANWB", "https://www.anwb.nl/vakantie/frankrijk/reisvoorbereiding/tol/betalen"),
        item("fr-critair", .zones, "In milieuzones (ZFE) en bij smog heb je een Crit'Air-sticker nodig. Bestel hem ruim vooraf, alleen via certificat-air.gouv.fr.",
             "Service-Public", "https://www.service-public.gouv.fr/particuliers/vosdroits/F33371"),
        item("fr-winter", .winter, "Van 1 november tot en met 31 maart in berggebieden met borden: vier winterbanden met sneeuwvloksymbool, of sneeuwkettingen of sneeuwsokken voor minstens twee aangedreven wielen.",
             "Service-Public", "https://www.service-public.gouv.fr/particuliers/actualites/A14389"),
        item("fr-spullen", .gear, "Gevarendriehoek en veiligheidshesje zijn verplicht. Leg het hesje binnen handbereik. Een blaastest hoeft niet.",
             "Service-Public", "https://www.service-public.gouv.fr/particuliers/vosdroits/F19459"),
        item("fr-flitsers", .special, "Een radardetector hebben of gebruiken is verboden, ook op je telefoon. Een navigatie of app mag alleen waarschuwen voor gevarenzones van enkele kilometers, niet voor de plek van een flitser.",
             "ANWB", "https://www.anwb.nl/vakantie/frankrijk/reisvoorbereiding/verkeersregels"),
        item("fr-telefoon", .special, "Geen oortjes of koptelefoon achter het stuur, en je telefoon niet in je hand, ook niet in de file.",
             "ANWB", "https://www.anwb.nl/vakantie/frankrijk/reisvoorbereiding/verkeersregels"),
    ])

    private static let italy = Checklist(code: "IT", name: "Italië", items: [
        item("it-tol", .toll, "De meeste autosnelwegen zijn tolwegen. Rijd je zonder badge door tol zonder poortjes, dan betaal je zelf online binnen 15 dagen.",
             "ANWB", "https://www.anwb.nl/vakantie/italie/reisvoorbereiding/tol"),
        item("it-ztl", .zones, "Veel stadscentra zijn verboden zonder vergunning (ZTL), met camera's. Vraag je hotel of parkeer buiten het centrum.",
             "ANWB", "https://www.anwb.nl/vakantie/italie/reisvoorbereiding/milieuzones"),
        item("it-winter", .winter, "Van 15 november tot 15 april op aangegeven wegen: winterbanden of sneeuwkettingen. Let op de borden. Van 15 mei tot 15 oktober mogen winter- en vierseizoenenbanden niet met een lagere snelheidsletter dan voorgeschreven.",
             "ANWB", "https://www.anwb.nl/vakantie/italie/reisvoorbereiding/verkeersregels"),
        item("it-spullen", .gear, "Neem een gevarendriehoek en hesjes mee. Stap je bij pech uit op de weg buiten de bebouwde kom, dan is een hesje verplicht.",
             "ACI", "https://aci.gov.it/codice-della-strada/art-162/"),
        item("it-licht", .special, "Buiten de bebouwde kom ook overdag licht aan: dimlicht of dagrijlicht.",
             "ANWB", "https://www.anwb.nl/vakantie/italie/reisvoorbereiding/verkeersregels"),
    ])

    private static let belgium = Checklist(code: "BE", name: "België", items: [
        item("be-tol", .toll, "Nu betaal je alleen tol in de Liefkenshoektunnel. België wil vanaf 1 mei 2027 een digitaal vignet invoeren. Dat plan is nog niet definitief.",
             "ANWB", "https://www.anwb.nl/vakantie/belgie/reisvoorbereiding/tol"),
        item("be-lez", .zones, "Brussel, Antwerpen en Gent hebben een lage-emissiezone. Met een Nederlands kenteken hoef je niet te registreren, maar je auto moet wel aan de eisen voldoen.",
             "ANWB", "https://www.anwb.nl/vakantie/belgie/reisvoorbereiding/milieuzones"),
        item("be-winter", .winter, "Winterbanden zijn niet verplicht, wel aan te raden. Sneeuwkettingen alleen op sneeuw of ijs.",
             "ANWB", "https://www.anwb.nl/vakantie/belgie/reisvoorbereiding/verkeersregels"),
        item("be-spullen", .gear, "Gevarendriehoek en veiligheidshesje zijn verplicht.",
             "ANWB", "https://www.anwb.nl/vakantie/belgie/reisvoorbereiding/verkeersregels"),
    ])
}
