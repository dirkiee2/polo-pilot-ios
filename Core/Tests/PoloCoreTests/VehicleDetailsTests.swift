import Foundation
import Testing
@testable import PoloCore

private let now = Date(timeIntervalSince1970: 1_798_264_800)

// Verzonnen antwoorden met de veldvorm van de RDW. Een kenteken met klinkers bestaat niet.
private func data(_ text: String) -> Data { Data(text.utf8) }
private let registration = data(#"[{"kenteken":"POLO26","merk":"VOLKSWAGEN","handelsbenaming":"POLO","eerste_kleur":"GRIJS","datum_eerste_toelating":"20210315","catalogusprijs":"22000","massa_rijklaar":"1100","maximum_trekken_massa_geremd":"1000","maximum_massa_trekken_ongeremd":"560","wam_verzekerd":"Ja","tellerstandoordeel":"Logisch","vervaldatum_apk":"20270315","openstaande_terugroepactie_indicator":"Ja"}]"#)
private let fuel = data(#"[{"brandstof_volgnummer":"1","brandstof_omschrijving":"Benzine","brandstof_verbruik_gecombineerd_wltp":"5.400","nettomaximumvermogen":"70.00","emissiecode_omschrijving":"6","uitlaatemissieniveau":"EURO 6 AP"}]"#)
private let status = data(#"[{"kenteken":"POLO26","referentiecode_rdw":"ABC200001","code_status":"P","status":"Producent heeft herstel gemeld"},{"kenteken":"POLO26","referentiecode_rdw":"ABC200002","code_status":"O","status":"Openstaande terugroepactie"}]"#)
private let actions = data(#"[{"referentiecode_rdw":"ABC200002","omschrijving_defect":"Defect","materi_le_gevolgen":"Gevolg","beschrijving_van_het_herstel":"Herstel","meer_informatie_via_telefoonnummer":"0800-1234567","datum_aankondiging_producent":"20260101"}]"#)
private let risks = data(#"[{"referentiecode_rdw":"ABC200002","code_mogelijk_gevaar":"ONG","mogelijk_gevaar":"Een ongeval"}]"#)
private let all = RDW.Answers(registration: registration, fuel: fuel, status: status, actions: actions, risks: risks)

private func details(_ answers: RDW.Answers, previous: VehicleDetails? = nil, at date: Date = now) throws -> VehicleDetails {
    guard case .details(let result, _) = RDW.combine(answers, plate: "PO-LO-26", previous: previous, now: date) else {
        throw CocoaError(.coderInvalidValue)
    }
    return result
}

@Suite struct Voertuiggegevens {
    @Test func leestAlleDelen() throws {
        let car = try details(all)
        #expect(car.plate == "POLO26")
        #expect(car.model == "Polo")
        #expect(car.color == "grijs")
        #expect(car.listPrice == 22_000)
        #expect(car.towBraked == 1000 && car.towUnbraked == 560)
        #expect(car.insured == true)
        #expect(car.factoryConsumption == 5.4)
        #expect(car.powerKW == 70)
        #expect(car.recalls?.map(\.code) == ["ABC200002", "ABC200001"])
        let open = try #require(car.openRecalls.first)
        #expect(open.defect == "Defect" && open.consequences == "Gevolg" && open.remedy == "Herstel" && open.risk == "Een ongeval")
        #expect(open.dialNumber == "08001234567")
        #expect(car.openRecalls.count == 1)
        #expect(try JSONDecoder().decode(VehicleDetails.self, from: JSONEncoder().encode(car)) == car)
    }

    @Test func ontbrekendeVeldenBlijvenOnbekend() throws {
        let car = try details(RDW.Answers(registration: data(#"[{"merk":"VOLKSWAGEN","eerste_kleur":"Niet geregistreerd"}]"#), fuel: data("[]"), status: data("[]")))
        #expect(car.color == nil && car.insured == nil && car.inspectionDue == nil && car.consumption == nil && car.hasOpenRecall == false)
        #expect(car.recalls == [])
    }

    @Test func deelsMisluktBehoudtHetVorige() throws {
        let first = try details(all)
        guard case .details(let second, let complete) = RDW.combine(RDW.Answers(registration: registration, status: status), plate: "POLO26",
                                                                    previous: first, now: now + 100) else { Issue.record("geen gegevens"); return }
        #expect(!complete)
        #expect(second.consumption == 5.4)
        #expect(second.openRecalls.first?.defect == "Defect")
        let third = try details(RDW.Answers(fuel: fuel), previous: first, at: now + 200)
        #expect(third.recallsCheckedAt == now && third.fetchedAt == now + 200)
        #expect(third.recalls == first.recalls)
    }

    @Test func anderKentekenNeemtNietsMee() {
        var old = VehicleDetails()
        old.plate = "AAAA11"
        old.consumption = 9
        guard case .details(let new, _) = RDW.combine(RDW.Answers(registration: registration), plate: "PO-LO-26", previous: old, now: now) else { return }
        #expect(new.consumption == nil && new.recalls == nil)
    }

    @Test func mislukkingEnOnbekendKenteken() {
        #expect(RDW.combine(RDW.Answers(), plate: "POLO26", previous: nil, now: now) == .unreachable)
        #expect(RDW.combine(RDW.Answers(registration: data("<html>")), plate: "POLO26", previous: nil, now: now) == .unreachable)
        #expect(RDW.combine(RDW.Answers(registration: data("[]")), plate: "POLO26", previous: nil, now: now) == .unknownPlate)
    }

    @Test func meldtAlleenNieuws() throws {
        let first = try details(all)
        #expect(RDW.news(from: nil, to: first) == nil)
        #expect(RDW.news(from: first, to: first) == nil)
        var new = first
        new.recalls?.append(Recall(code: "ABC200003", statusCode: "O"))
        new.inspectionDue = first.inspectionDue.map { $0 + 365 * 86_400 }
        let text = try #require(RDW.news(from: first, to: new))
        #expect(text.contains("terugroepactie") && text.contains("APK"))
        #expect(!RDW.isDue(first, now: now + 29 * 86_400))
        #expect(RDW.isDue(first, now: now + 31 * 86_400))
        #expect(RDW.isDue(nil, now: now))
    }

    @Test func adressenVanDeVerzoeken() {
        #expect(RDW.url(.registration, plate: "po-lo-26")?.absoluteString == "https://opendata.rdw.nl/resource/m9d7-ebf2.json?kenteken=POLO26")
        #expect(RDW.url(.fuel, plate: "x&y") == nil)
        #expect(RDW.url(.actions, codes: []) == nil)
        let url = RDW.url(.actions, codes: ["A1", "B'2"])?.absoluteString.removingPercentEncoding
        #expect(url?.hasSuffix("$where=referentiecode_rdw in('A1','B2')") == true)
        #expect(RDW.codes(status: status) == ["ABC200001", "ABC200002"])
    }

    @Test func fabrieksopgaveIsDeStartschatting() throws {
        func current(_ refuels: [Refuel], factory: Double?, km: Double) -> CarEstimate.Fuel? {
            var car = Car()
            (car.plate, car.factoryPlate, car.factoryConsumption, car.tankLiters) = ("PO-LO-26", "POLO26", factory, 40)
            var trip = Trip(startedAt: now + 7200)
            trip.endedAt = now + 9000
            trip.gpsMeters = km * 1000
            return CarEstimate.current(car: car, trips: [trip], refuels: refuels, now: now + 10_000)
        }
        let one = [Refuel(date: now, liters: 30, odometer: 1000)]
        #expect(current(one, factory: nil, km: 100) == nil)
        let estimate = try #require(current(one, factory: 5, km: 100))
        #expect(estimate.isFactory)
        #expect(abs((estimate.liters ?? -1) - 35) < 0.001)
        let two = one + [Refuel(date: now + 3600, liters: 30, odometer: 1500)]
        #expect(current(two, factory: 5, km: 100)?.isFactory == false)
        // Onderweg komt het bereik van het dashboard, dus niet uit de fabrieksopgave.
        #expect(CarEstimate.fuel(rangeKm: 200, refuels: [], tankLiters: 40, factory: 5)?.isFactory == false)
    }

    @Test func fabrieksopgaveVervaltMetHetKenteken() {
        var car = Car()
        car.plate = "PO-LO-26"
        car.factoryConsumption = 5.4
        car.factoryPlate = "POLO26"
        #expect(car.factory == 5.4)
        car.plate = "PO-LO-27"
        #expect(car.factory == nil)
    }
}
