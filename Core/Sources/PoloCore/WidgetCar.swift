import Foundation

/// Wat de auto-widgets tonen. Bewust zonder kenteken en adressen: een widget is ook op een vergrendelde iPhone te zien.
/// Alles is optioneel, zodat een oudere of lege stand leesbaar blijft.
public struct WidgetCar: Codable, Equatable, Sendable {
    public var odometer: Int?
    public var rangeKm: Int?
    /// Tussen 0 en 1.
    public var tankLevel: Double?
    /// Het bereik komt uit de fabrieksopgave.
    public var isFactory: Bool?
    public var inspectionDue: Date?
    public var serviceKm: Int?
    public var serviceDate: Date?
    public var monthKm: Double?
    /// Begin van de maand waarvoor `monthKm` geldt.
    public var monthStart: Date?

    public init() {}

    public init(trips: [Trip], car: Car, odometer: Int?, fuel: CarEstimate.Fuel?, now: Date, calendar: Calendar) {
        self.odometer = odometer
        // Naar beneden afronden: liever een kilometer te weinig dan te veel beloven.
        rangeKm = fuel.map { Int($0.rangeKm) }
        tankLevel = fuel?.level
        isFactory = fuel?.isFactory
        inspectionDue = car.inspectionDue
        serviceKm = car.serviceKm
        serviceDate = car.serviceDate
        // Zonder ritten is er niets bekend, en dat is iets anders dan nul kilometer.
        if !trips.isEmpty, let month = Statistics.recentMonths(trips, count: 1, now: now, calendar: calendar).first {
            monthKm = month.km
            monthStart = month.start
        }
    }

    /// In een nieuwe maand, zonder dat de app open is geweest, is er nog niets gereden.
    public func kmThisMonth(at now: Date, calendar: Calendar) -> Double? {
        guard let monthKm, let monthStart else { return nil }
        return calendar.isDate(monthStart, equalTo: now, toGranularity: .month) ? monthKm : 0
    }

    /// Wat het eerst aan de beurt is.
    public struct Due: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case inspection, service }
        public var kind: Kind
        public var date: Date?
        /// Kilometers tot de beurt, alleen als die bijna is of als er geen datum is.
        public var kmLeft: Int?
        public var serviceKm: Int?
        public var status: DueStatus?

        public var title: String { kind == .inspection ? "APK" : "Beurt" }

        public func text(timeZone: TimeZone = .current) -> String {
            if let kmLeft { return kmLeft < 0 ? "Nu nodig" : "Over \(Dutch.number(Double(kmLeft))) km" }
            if let date { return status == .late && kind == .inspection ? "Verlopen" : Dutch.day(date, timeZone: timeZone) }
            return serviceKm.map { "Bij \(Dutch.number(Double($0))) km" } ?? "–"
        }
    }

    public func nextDue(at now: Date, calendar: Calendar) -> Due? {
        let service = GarageReminders.serviceStatus(ServicePlan(km: serviceKm, date: serviceDate), odometer: odometer, now: now, calendar: calendar)
        // Is de beurt op kilometers al bijna, dan gaat die voor elke datum.
        if let serviceKm, let odometer, serviceKm - odometer <= GarageReminders.kmMargin {
            let inspectionIsLate = inspectionDue.map { GarageReminders.inspectionStatus($0, now: now, calendar: calendar) == .late } ?? false
            if !inspectionIsLate { return Due(kind: .service, kmLeft: serviceKm - odometer, serviceKm: serviceKm, status: service) }
        }
        if let inspectionDue, serviceDate.map({ inspectionDue <= $0 }) ?? true {
            return Due(kind: .inspection, date: inspectionDue, status: GarageReminders.inspectionStatus(inspectionDue, now: now, calendar: calendar))
        }
        if let serviceDate { return Due(kind: .service, date: serviceDate, serviceKm: serviceKm, status: service) }
        return serviceKm.map { Due(kind: .service, serviceKm: $0, status: service) }
    }
}
