import Foundation

public enum StopCheck {
    public static func margin(rangeKm: Double, stopKm: Double, reserveKm: Double) -> Double {
        rangeKm - stopKm - reserveKm
    }

    /// Bij precies nul marge luidt het advies ook: eerder stoppen.
    public static func isTooFar(margin: Double) -> Bool { margin <= 0 }
}

/// Vergelijkt een tankstation op de route met een goedkoper station waarvoor je omrijdt.
public struct Detour: Equatable, Sendable {
    public var gross: Double
    /// Kosten van de extra brandstof, of `nil` als de omrijafstand onbekend is.
    public var extraFuelCost: Double?

    public var net: Double? { extraFuelCost.map { gross - $0 } }

    public init(routePrice: Double, detourPrice: Double, liters: Double, extraKm: Double?, consumption: Double?) {
        gross = liters * (routePrice - detourPrice)
        if let extraKm, let consumption {
            extraFuelCost = extraKm * consumption / 100 * routePrice
        } else {
            extraFuelCost = nil
        }
    }
}
