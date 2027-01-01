import Foundation
import Testing
@testable import PoloCore

private let t0 = Date(timeIntervalSince1970: 1_798_264_800)
private let metersPerDegree = 6_371_000 * Double.pi / 180

/// Punt op `km` noordwaarts vanaf een fictief begin.
private func at(_ km: Double, _ seconds: Double, speed: Double? = 30, accuracy: Double = 8) -> GeoSample {
    GeoSample(time: t0 + seconds, latitude: 50 + km * 1000 / metersPerDegree, longitude: 8, accuracy: accuracy, speed: speed)
}

private func trip(_ plan: TripPlan = TripPlan()) -> ActiveTrip {
    ActiveTrip(trip: Trip(startedAt: t0), plan: plan)
}

/// Rijdt met een punt per minuut op 120 km/u.
@discardableResult
private func drive(_ active: inout ActiveTrip, from km: Double, to end: Double, start: Double) -> (events: [TripEvent], seconds: Double) {
    var events: [TripEvent] = [], position = km, seconds = start
    while position <= end + 0.001 {
        events += active.receive([at(position, seconds)], now: t0 + seconds)
        position += 2
        seconds += 60
    }
    return (events, seconds - 60)
}

@Suite struct Afstand {
    @Test func teltGeredenKilometers() {
        var a = trip()
        drive(&a, from: 0, to: 100, start: 0)
        #expect(abs(a.trip.gpsMeters - 100_000) < 5)
        #expect(!a.trip.hasGap)
        #expect(a.trip.start?.latitude == 50)
    }

    @Test func houdtBijWanneerWelkeAfstandIsGereden() {
        var a = trip()
        drive(&a, from: 0, to: 20, start: 0)
        // Doorrijden geeft hooguit om de vijf minuten een stap.
        #expect(a.trip.progress == [300, 10_000, 600, 20_000])
        // Na een uur stil blijft het einde van voor de stop staan.
        _ = a.receive([at(22, 4200)], now: t0 + 4200)
        #expect(a.trip.progress == [300, 10_000, 600, 20_000, 4200, 22_000])
        _ = a.receive([at(24, 4260)], now: t0 + 4260)
        _ = a.receive([at(26, 4320)], now: t0 + 4320)
        #expect(a.trip.progress == [300, 10_000, 600, 20_000, 4200, 22_000, 4320, 26_000])
        #expect(a.finished(at: t0 + 4320).progress == a.trip.progress)
    }

    @Test func ookUitrollenEnWegrijdenTijdensEenPauzeTellenInDeStappen() {
        var a = trip()
        drive(&a, from: 0, to: 10, start: 0)
        a.pause(at: t0 + 300)
        _ = a.receive([at(11, 360)], now: t0 + 360)
        #expect(a.trip.progress == [300, 10_000, 360, 11_000])
        _ = a.receive([at(13, 1200)], now: t0 + 1200)
        #expect(a.pausedAt == nil && a.trip.progress == [300, 10_000, 360, 11_000, 1200, 13_000])
    }

    @Test func ruisBijStilstandTeltNiet() {
        var a = trip()
        for i in 0..<300 {
            _ = a.receive([at(i.isMultiple(of: 2) ? 0 : 0.03, Double(i), speed: 0.3)], now: t0 + Double(i))
        }
        #expect(a.trip.gpsMeters == 0)
    }

    @Test func langzaamRijdenGaatNietVerloren() {
        var a = trip()
        _ = a.receive([at(0, 0)], now: t0)
        for i in 1...100 { _ = a.receive([at(Double(i) / 1000, Double(i), speed: 1)], now: t0 + Double(i)) }
        _ = a.receive([at(0.15, 110, speed: 10)], now: t0 + 110)
        #expect(abs(a.trip.gpsMeters - 150) < 1)
    }

    @Test func onmogelijkeSprongEnOnbruikbarePuntenVervallen() {
        var a = trip()
        _ = a.receive([at(0, 0), at(50, 10), at(1, 20, accuracy: 500), at(1, 20, accuracy: -1), at(1, 9999)], now: t0 + 30)
        #expect(a.trip.gpsMeters == 0)
    }

    @Test func tunnelTeltHemelsbreedEnWordtGemeld() {
        var a = trip()
        _ = a.receive([at(0, 0), at(14, 600)], now: t0 + 600)
        #expect(abs(a.trip.gpsMeters - 14_000) < 1)
        #expect(a.trip.hasGap)
        #expect(a.trip.breaks.isEmpty)
    }

    @Test func dubbeleEnOudePuntenTellenNiet() {
        var a = trip()
        _ = a.receive([at(1, 60), at(0, 0)], now: t0 + 60)
        _ = a.receive([at(1, 60), at(0.5, 30)], now: t0 + 61)
        #expect(abs(a.trip.gpsMeters - 1000) < 1)
    }
}

@Suite struct Pauze {
    @Test func meldtNaTweeUurEnDaarnaElkHalfuur() {
        var a = trip()
        let (events, _) = drive(&a, from: 0, to: 310, start: 0)
        #expect(events == [.breakDue(drivenMinutes: 120), .breakDue(drivenMinutes: 150)])
    }

    @Test func hervattenBegintNieuwStuk() {
        var a = trip()
        a.pause(at: t0 + 3600)
        #expect(a.pausedAt == t0 + 3600)
        a.resume(at: t0 + 4800)
        #expect(a.trip.breaks == [Break(start: t0 + 3600, end: t0 + 4800)])
        #expect(a.breakDueAt == t0 + 4800 + 7200)
        #expect(a.trip.drivingSeconds(at: t0 + 5400) == 4200)
    }

    @Test func vergetenPauzeWordtAlsnogHerkend() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        let back = end + 25 * 60
        #expect(a.receive([at(60.1, back)], now: t0 + back) == [.automaticBreak(minutes: 25)])
        #expect(a.trip.breaks == [Break(start: t0 + end, end: t0 + back, automatic: true)])
        #expect(a.breakDueAt == t0 + back + 7200)
    }

    @Test func korteStopIsGeenPauze() {
        var a = trip()
        _ = a.receive([at(0, 0), at(0.1, 600)], now: t0 + 600)
        #expect(a.trip.breaks.isEmpty)
        #expect(a.breakDueAt == t0 + 7200)
    }

    @Test func wegrijdenHervatMaarWandelenNiet() {
        var a = trip()
        _ = a.receive([at(0, 0)], now: t0)
        a.pause(at: t0 + 60)
        #expect(a.receive([at(0.4, 400, speed: 1.4)], now: t0 + 400).isEmpty)
        #expect(a.pausedAt != nil)
        #expect(a.receive([at(0.5, 1260, speed: 14)], now: t0 + 1260) == [.automaticResume])
        #expect(a.pausedAt == nil)
        #expect(a.trip.breaks == [Break(start: t0 + 60, end: t0 + 1260)])
        #expect(abs(a.trip.gpsMeters - 500) < 1)
    }

    @Test func pauzeIndrukkenOpDeAfritHervatNietMeteen() {
        var a = trip()
        _ = a.receive([at(0, 0)], now: t0)
        a.pause(at: t0 + 10)
        #expect(a.receive([at(0.4, 34, speed: 15), at(0.7, 60, speed: 8)], now: t0 + 60).isEmpty)
        #expect(a.pausedAt == t0 + 10)
        #expect(abs(a.trip.gpsMeters - 700) < 1)
        #expect(a.receive([at(1.1, 700, speed: 12)], now: t0 + 700) == [.automaticResume])
        #expect(a.trip.breaks == [Break(start: t0 + 10, end: t0 + 700)])
    }

    @Test func geenAansporingTijdensStilstand() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 220, start: 0)
        #expect(end == 6600)
        #expect(a.check(at: t0 + 7600).isEmpty)
        #expect(a.check(at: t0 + 7601).isEmpty)
    }

    @Test func zonderGPSBlijftDePauzemeldingWerken() {
        var a = trip()
        #expect(a.check(at: t0 + 7199).isEmpty)
        #expect(a.check(at: t0 + 7200) == [.breakDue(drivenMinutes: 120)])
    }

    @Test func korterIntervalGeldtMeteenZonderDubbeleMelding() {
        var a = trip()
        _ = a.receive([at(0, 0)], now: t0)
        a.setPlan(TripPlan(reserveKm: 60, breakMinutes: 60), at: t0 + 1800)
        #expect(a.breakDueAt == t0 + 3600)
        a.setPlan(TripPlan(reserveKm: 60, breakMinutes: 10), at: t0 + 700)
        #expect(a.check(at: t0 + 701).isEmpty)
    }
}

@Suite struct Aankomst {
    @Test func vergetenAfTeRondenGebruiktHetMomentVanStilstaan() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        // De app blijft lopen, dus de klok ziet de auto stilstaan.
        for tick in stride(from: 20.0, through: 300, by: 20) { _ = a.check(at: t0 + end + tick) }
        #expect(a.check(at: t0 + end + 2699).isEmpty)
        #expect(a.check(at: t0 + end + 2700) == [.stillParked])
        #expect(a.check(at: t0 + end + 5000).isEmpty)
        let result = a.finished(at: t0 + end + 9000)
        #expect(result.endedAt == t0 + end)
        #expect(result.end != nil)
    }

    @Test func pauzeGevolgdDoorAfrondenIsAankomst() {
        var a = trip()
        a.pause(at: t0 + 3600)
        let result = a.finished(at: t0 + 7200)
        #expect(result.endedAt == t0 + 3600)
        #expect(result.breaks.isEmpty)
    }

    @Test func directAfrondenGebruiktNu() {
        var a = trip()
        _ = a.receive([at(0, 0), at(2, 60)], now: t0 + 60)
        #expect(a.finished(at: t0 + 120).endedAt == t0 + 120)
    }
}

@Suite struct Bereik {
    @Test func looptAfMetGeredenKilometersEnMeldtEenKeer() {
        var a = trip()
        a.setRange(km: 310, at: t0)
        a.setStop(km: 235, name: "Rustplaats", at: t0)
        #expect(a.marginKm == 15)
        let (events, _) = drive(&a, from: 0, to: 240, start: 0)
        #expect(!events.contains { if case .lowRange = $0 { true } else { false } })
        #expect(a.stopKm == nil)
        #expect(abs((a.rangeKm ?? 0) - 70) < 0.1)
        let later = drive(&a, from: 242, to: 262, start: 7260).events
        #expect(later.filter { if case .lowRange = $0 { true } else { false } } == [.lowRange(km: 59)])
    }

    @Test func nieuweStandNaTankenTeltVanafDaar() {
        var a = trip()
        a.setRange(km: 200, at: t0)
        let (_, end) = drive(&a, from: 0, to: 100, start: 0)
        a.setRange(km: 600, at: t0 + end)
        drive(&a, from: 102, to: 150, start: end + 60)
        #expect(abs((a.rangeKm ?? 0) - 550) < 0.1)
    }

    @Test func overleeftOpslaan() throws {
        var a = trip()
        a.setRange(km: 310, at: t0)
        a.setStop(km: 100, name: "Stop", at: t0)
        drive(&a, from: 0, to: 10, start: 0)
        let copy = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(a))
        #expect(copy.marginKm == a.marginKm)
        #expect(copy.anchor?.latitude == a.anchor?.latitude)
    }
}

@Suite struct SlimStoppen {
    /// Verbinding weg op de parkeerplaats, met stilstand en een wandeling erna.
    private func parked(_ a: inout ActiveTrip, at km: Double, from seconds: Double, minutes: Int) {
        a.leaveCar(at: t0 + seconds)
        for minute in 1...minutes {
            let time = seconds + Double(minute) * 60
            #expect(a.receive([at(km + 0.02, time, speed: 1)], now: t0 + time) != [.automaticResume])
        }
    }

    @Test func tankstopSplitstDeRitNiet() {
        var a = trip()
        let (_, stop) = drive(&a, from: 0, to: 60, start: 0)
        parked(&a, at: 60, from: stop, minutes: 10)
        #expect(a.check(at: t0 + stop + 600).isEmpty)
        a.returnToCar(at: t0 + stop + 600)
        #expect(a.pausedAt == nil && !a.finishesWhenParked)

        let (events, end) = drive(&a, from: 62, to: 120, start: stop + 660)
        #expect(events.isEmpty)
        parked(&a, at: 120, from: end, minutes: 29)
        #expect(a.check(at: t0 + end + 1799).isEmpty)
        #expect(a.check(at: t0 + end + 1800) == [.finishDue])

        // Ook uren later, bijvoorbeeld na een herstart, geldt het moment van aankomst.
        let result = a.finished(at: t0 + end + 20_000)
        #expect(result.endedAt == t0 + end)
        #expect(result.breaks == [Break(start: t0 + stop, end: t0 + stop + 600)])
        #expect(abs(result.gpsMeters - 120_000) < 100)
    }

    @Test func wegrijdenZonderVerbindingHervat() {
        var a = trip()
        let (_, stop) = drive(&a, from: 0, to: 60, start: 0)
        parked(&a, at: 60, from: stop, minutes: 10)
        #expect(a.receive([at(61, stop + 660)], now: t0 + stop + 660) == [.automaticResume])
        #expect(!a.finishesWhenParked)
        #expect(a.trip.breaks == [Break(start: t0 + stop, end: t0 + stop + 660)])
        #expect(a.check(at: t0 + stop + 3000).isEmpty)
    }

    @Test func rijdenNaDertigMinutenHoortNietMeerBijDeRit() {
        var a = trip()
        let (_, stop) = drive(&a, from: 0, to: 60, start: 0)
        a.leaveCar(at: t0 + stop)
        #expect(a.receive([at(75, stop + 7200)], now: t0 + stop + 7200) == [.finishDue])
        #expect(a.finished(at: t0 + stop + 7200).endedAt == t0 + stop)
        #expect(abs(a.trip.gpsMeters - 60_000) < 5)
    }

    @Test func haperendeVerbindingIsGeenPauze() {
        var a = trip()
        _ = a.receive([at(0, 0)], now: t0)
        a.leaveCar(at: t0 + 60)
        a.returnToCar(at: t0 + 90)
        #expect(a.pausedAt == nil && a.trip.breaks.isEmpty)
        #expect(a.breakDueAt == t0 + 7200)
    }

    @Test func eigenPauzeBlijftStaanBijVerbinden() {
        var a = trip()
        a.pause(at: t0 + 600)
        a.returnToCar(at: t0 + 900)
        #expect(a.pausedAt == t0 + 600)
        #expect(a.check(at: t0 + 3000).isEmpty)
    }

    @Test func alLangStilGebruiktHetMomentVanStilstaan() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        a.leaveCar(at: t0 + end + 900)
        #expect(a.pausedAt == t0 + end)
    }

    @Test func vlagOverleeftOpslaan() throws {
        var a = trip()
        a.leaveCar(at: t0 + 60)
        let copy = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(a))
        #expect(copy.finishesWhenParked)
        #expect(copy.isFinishDue(at: t0 + 1860))
    }
}

@Suite struct RitHerkennen {
    private let arrival = Place(latitude: 50, longitude: 8)

    private func suggests(_ sample: GeoSample, last: Date? = nil, now: Double = 1000, arrival: Place?) -> Bool {
        DriveDetection.shouldSuggest(sample, lastArrival: arrival, lastSuggestion: last, now: t0 + now)
    }

    @Test func snelheidOfAfstandEnJongGenoeg() {
        #expect(suggests(at(0, 990, speed: 9), arrival: nil))
        #expect(!suggests(at(0, 990, speed: 8), arrival: arrival))
        #expect(suggests(at(1.2, 990, speed: nil, accuracy: 100), arrival: arrival))
        #expect(!suggests(at(1.2, 990, speed: nil, accuracy: 500), arrival: arrival))
        #expect(!suggests(at(1.2, 800, speed: 30), arrival: arrival))
        #expect(!suggests(at(5, 990, speed: nil), arrival: Place(latitude: 0, longitude: 0, address: "Ingetypt")))
    }

    @Test func hooguitEensPerTweeUur() {
        #expect(!suggests(at(0, 990), last: t0, now: 1000, arrival: nil))
        #expect(suggests(at(0, 7190), last: t0, now: 7200, arrival: nil))
    }
}

@Suite struct VergetenRit {
    /// Rijdt een uur en staat dan stil, terwijl de klok van de app blijft lopen.
    private func parkedAndAlive() -> (trip: ActiveTrip, end: Double) {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        for tick in stride(from: 20.0, through: 600, by: 20) { _ = a.check(at: t0 + end + tick) }
        return (a, end)
    }

    @Test func naVierUurStilstandIsElkeRitKlaar() {
        let (parked, end) = parkedAndAlive()
        var a = parked
        #expect(!a.isFinishDue(at: t0 + end + 14_399))
        #expect(a.check(at: t0 + end + 14_400) == [.finishDue])
        let result = a.finished(at: t0 + end + 90_000)
        #expect(result.endedAt == t0 + end)
        #expect(result.end != nil && result.endMissing == nil && !result.hasGap)
    }

    @Test func ookMetEenEigenPauze() {
        var a = trip()
        a.pause(at: t0 + 3600)
        #expect(!a.isFinishDue(at: t0 + 3600 + 14_399))
        #expect(a.isFinishDue(at: t0 + 3600 + 14_400))
        #expect(a.finished(at: t0 + 100_000).endedAt == t0 + 3600)
    }

    @Test func gestoptTijdensHetRijdenIsDeAankomstOnbekend() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        // Na een herstart loopt de klok weer, maar het gat blijft.
        _ = a.check(at: t0 + end + 3600)
        _ = a.check(at: t0 + end + 3620)
        let result = a.finished(at: t0 + end + 20_000)
        #expect(result.endMissing == true && result.hasGap)
        #expect(result.endedAt == t0 + end)
        #expect(result.end == nil)
        #expect(abs(result.gpsMeters - 60_000) < 5)
    }

    @Test func stilstaandeMetingBewijstDeAankomst() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        _ = a.receive([at(60.01, end + 30, speed: 0)], now: t0 + end + 30)
        #expect(a.finished(at: t0 + end + 20_000).endMissing == nil)
    }

    @Test func naEenGatWeerStilstaanElders() {
        var a = trip()
        let (_, end) = drive(&a, from: 0, to: 60, start: 0)
        _ = a.receive([at(90, end + 3600, speed: 0)], now: t0 + end + 3600)
        #expect(a.finished(at: t0 + end + 20_000).endMissing == true)
    }

    @Test func rijdenNaVierUurHoortNietMeerBijDeRit() {
        let (parked, end) = parkedAndAlive()
        var a = parked
        #expect(a.receive([at(90, end + 20_000)], now: t0 + end + 20_000) == [.finishDue])
        #expect(abs(a.trip.gpsMeters - 60_000) < 5)
    }

    @Test func zonderEnigeMetingIsAlleenHetBeginBekend() {
        let a = trip()
        #expect(a.isFinishDue(at: t0 + 14_400))
        let result = a.finished(at: t0 + 90_000)
        #expect(result.endedAt == t0 && result.endMissing == true)
        #expect(a.finished(at: t0 + 600).endedAt == t0 + 600)
    }

    @Test func geschatBereikWaarschuwtEnOverleeftOpslaan() throws {
        var a = trip()
        a.setRange(km: 40, at: t0, estimated: true)
        let copy = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(a))
        #expect(copy.rangeIsEstimate)
        #expect(a.check(at: t0 + 10) == [.lowRange(km: 40)])
        a.setRange(km: 300, at: t0 + 20)
        #expect(!a.rangeIsEstimate)
    }

    @Test func schattingDieRondDeReserveSchommeltMeldtEenKeer() {
        var a = trip()
        func estimate(_ km: Double, _ seconds: Double) -> [TripEvent] {
            a.setRange(km: km, at: t0 + seconds, estimated: true)
            return a.check(at: t0 + seconds)
        }
        #expect(estimate(55, 0) == [.lowRange(km: 55)])
        #expect(estimate(70, 10).isEmpty && estimate(58, 20).isEmpty)
        #expect(estimate(75, 30).isEmpty && estimate(59, 40).isEmpty)
        // Pas ruim boven de reserve telt een volgende keer weer.
        #expect(estimate(76, 50).isEmpty)
        #expect(estimate(59, 60) == [.lowRange(km: 59)])
    }

    @Test func geschatBereikVanNulGeeftGeenMelding() {
        var a = trip()
        // Waarschijnlijk is een tankbeurt niet genoteerd.
        a.setRange(km: 0, at: t0, estimated: true)
        #expect(a.check(at: t0 + 10) == [])
        a.setRange(km: 300, at: t0 + 20, estimated: true)
        a.setRange(km: 40, at: t0 + 30, estimated: true)
        #expect(a.check(at: t0 + 40) == [.lowRange(km: 40)])
    }
}
