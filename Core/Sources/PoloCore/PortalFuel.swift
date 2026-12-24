import Foundation

public extension CarEstimate {
    /// Verbruik volgens een meting met tankinhoud én actieradius, als er niets beters is.
    static func measuredConsumption(_ car: Car) -> Double? {
        guard let percent = car.portalFuelPercent, let range = car.portalRangeKm, percent > 0, range > 0 else { return nil }
        let per100 = Double(percent) / 100 * car.tankLiters / Double(range) * 100
        return FuelLog.plausible.contains(per100) ? per100 : nil
    }

    /// Wat er naar schatting in de tank zit. Eén regel: neem het nieuwste ijkpunt, een volle tank of een meting van
    /// Volkswagen of het dashboard. Tel daar latere tankbeurten bij en trek af wat er sindsdien is gereden.
    /// `nil` zonder ijkpunt of verbruik, of als er daarna een tankbeurt niet is genoteerd.
    static func current(car: Car, trips: [Trip], refuels: [Refuel], active: Trip? = nil, now: Date) -> Fuel? {
        let tank = car.tankLiters
        let full = refuels.filter(\.isFull).max { $0.date < $1.date }
        var measured = car.portalFuelPercent == nil && car.portalRangeKm == nil ? nil : car.portalFuelReadAt
        if let readAt = measured, let full, full.date >= readAt { measured = nil }
        let own = FuelLog.average(FuelLog.consumption(refuels))
        let factory = car.factory.flatMap { $0 > 0 ? $0 : nil }
        guard tank > 0, let date = measured ?? full?.date else { return nil }
        let later = refuels.filter { $0.date > date }.sorted { $0.date < $1.date }
        guard !later.contains(where: \.missedPrevious) else { return nil }
        let all = trips + (active.map { [$0] } ?? [])
        guard let consumption = own ?? factory ?? measuredConsumption(car) else {
            // Een afgelezen bereik geldt ook zonder verbruik: min wat er sindsdien is gereden, tot je weer tankt.
            guard measured != nil, later.isEmpty, let range = car.portalRangeKm else { return nil }
            let km = driven(since: date, trips: all, now: now)
            return Fuel(rangeKm: max(0, Double(range) - km), source: car.fuelFromDashboard == true ? .dashboard : .volkswagen,
                        measuredAt: date, drivenKm: km)
        }

        let measuredRange = measured == nil ? nil : car.portalRangeKm.map(Double.init)
        var liters = tank
        if measured != nil {
            liters = car.portalFuelPercent.map { Double($0) / 100 * tank } ?? min(tank, (measuredRange ?? 0) * consumption / 100)
        }
        var range = measuredRange ?? liters / consumption * 100
        /// Is het bereik uit het verbruik berekend, en niet alleen gemeten min gereden?
        var computed = measuredRange == nil

        // Een meting heeft alleen een echte stand als die op hetzelfde moment is genoteerd.
        let stand: Int? = if measured == nil {
            full?.odometer
        } else if let readAt = car.odometerReadAt, abs(readAt.timeIntervalSince(date)) <= 60 {
            car.odometerReading
        } else {
            nil
        }
        let odometerNow = odometer(trips: trips, refuels: refuels, active: active, car: car, now: now)
        func drivenKm(until moment: Date?, odometer: Int?) -> Double {
            if let stand, let odometer, odometer >= stand { return Double(odometer - stand) }
            return driven(since: date, until: moment, trips: all, now: now)
        }
        var counted = 0.0
        func drive(to km: Double) {
            let distance = max(0, km - counted)
            counted += distance
            liters = max(0, liters - distance * consumption / 100)
            range = max(0, range - distance)
        }
        for refuel in later {
            drive(to: drivenKm(until: refuel.date, odometer: refuel.odometer))
            // Nooit meer dan er op dat moment in paste.
            let added = max(0, min(refuel.liters, tank - liters))
            liters += added
            range += added / consumption * 100
            if added > 0 { computed = true }
        }
        drive(to: drivenKm(until: nil, odometer: odometerNow))

        let clamped = min(tank, max(0, liters))
        let source: Fuel.Source = measured == nil ? .fullTank : car.fuelFromDashboard == true ? .dashboard : .volkswagen
        return Fuel(liters: clamped, level: clamped / tank, rangeKm: range, isFactory: computed && own == nil && factory != nil,
                    source: source, measuredAt: date, drivenKm: counted)
    }
}

public extension CarEstimate.Fuel {
    /// Waar het getal vandaan komt, voor onder de meter. `nil` bij een zelf ingevulde actieradius onderweg.
    func sourceText(timeZone: TimeZone = .current) -> String? {
        guard let source, let measuredAt else { return nil }
        let day = Dutch.format(measuredAt, "d MMM", timeZone)
        let moment = "gemeten \(day) om \(Dutch.clock(measuredAt, timeZone: timeZone))"
        var text = switch source {
        case .fullTank: "Sinds je volle tank op \(day)"
        case .volkswagen: "Volkswagen, \(moment)"
        case .dashboard: "Dashboard, \(moment)"
        }
        if let drivenKm, drivenKm >= 0.5 { text += ", min \(Dutch.number(drivenKm)) km gereden, schatting" }
        return text
    }
}
