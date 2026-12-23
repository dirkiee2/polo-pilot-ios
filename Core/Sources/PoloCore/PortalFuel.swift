import Foundation

public extension CarEstimate {
    /// Tank en bereik uit de laatste portaalmeting, min wat er sindsdien is gereden.
    /// `nil` zonder meting, na een latere tankbeurt, of als er iets ontbreekt dat niet te berekenen is.
    static func portalFuel(car: Car, trips: [Trip], refuels: [Refuel], active: Trip? = nil, now: Date) -> Fuel? {
        let tank = car.tankLiters
        guard let readAt = car.portalFuelReadAt, tank > 0, !refuels.contains(where: { $0.date > readAt }) else { return nil }
        let driven = driven(since: readAt, trips: trips + (active.map { [$0] } ?? []), now: now)
        let own = FuelLog.average(FuelLog.consumption(refuels))
        let consumption = (own ?? car.factory).flatMap { $0 > 0 ? $0 : nil }
        let measuredLiters = car.portalFuelPercent.map { Double($0) / 100 * tank }
        let measuredRange = car.portalRangeKm.map(Double.init)
        let rangeLeft = measuredRange.map { max(0, $0 - driven) }

        let liters: Double, range: Double
        /// Is het verbruik gebruikt om iets te berekenen?
        let usedConsumption: Bool
        if let measuredLiters, let measuredRange, let rangeLeft {
            range = rangeLeft
            usedConsumption = driven > 0 && consumption != nil
            if driven <= 0 {
                liters = measuredLiters
            } else if let consumption {
                liters = measuredLiters - driven * consumption / 100
            } else if measuredRange > 0 {
                liters = measuredLiters * rangeLeft / measuredRange
            } else {
                return nil
            }
        } else if let measuredLiters, let consumption {
            liters = measuredLiters - driven * consumption / 100
            range = max(0, liters) / consumption * 100
            usedConsumption = true
        } else if let rangeLeft, let consumption {
            range = rangeLeft
            liters = rangeLeft * consumption / 100
            usedConsumption = true
        } else {
            return nil
        }
        let clamped = min(tank, max(0, liters))
        return Fuel(liters: clamped, level: clamped / tank, rangeKm: range, isFactory: usedConsumption && own == nil,
                    measuredAt: readAt, drivenKm: driven)
    }

    /// Wat er naar schatting in de tank zit: de portaalmeting als die nieuwer is dan de laatste volle tank
    /// met kilometerstand, anders gerekend vanaf die tank.
    static func current(car: Car, trips: [Trip], refuels: [Refuel], active: Trip? = nil, now: Date) -> Fuel? {
        let lastFull = refuels.filter { $0.isFull && $0.odometer != nil }.map(\.date).max()
        if let readAt = car.portalFuelReadAt, readAt > lastFull ?? .distantPast,
           let measured = portalFuel(car: car, trips: trips, refuels: refuels, active: active, now: now) {
            return measured
        }
        let odometer = odometer(trips: trips, refuels: refuels, active: active, car: car, now: now)
        return fuel(refuels: refuels, odometer: odometer, tankLiters: car.tankLiters, factory: car.factory)
    }
}

public extension CarEstimate.Fuel {
    /// Waar het getal vandaan komt, voor onder de meter. `nil` als het niet uit het portaal komt.
    func sourceText(timeZone: TimeZone = .current) -> String? {
        guard let measuredAt else { return nil }
        var text = "Volkswagen, gemeten \(Dutch.format(measuredAt, "d MMM", timeZone)) om \(Dutch.clock(measuredAt, timeZone: timeZone))"
        if let drivenKm, drivenKm >= 0.5 { text += "\nmin \(Dutch.number(drivenKm)) km gereden, schatting" }
        return text
    }
}
