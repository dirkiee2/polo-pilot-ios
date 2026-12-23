import SwiftUI
import UIKit

/// Keuze bij Instellingen. Donker is de standaard, zodat er voor wie niets kiest niets verandert.
enum AppTheme: String, CaseIterable, Sendable {
    case dark, light, system

    var label: String {
        switch self {
        case .dark: "Donker"
        case .light: "Licht"
        case .system: "Systeem"
        }
    }

    /// `nil` volgt de iPhone.
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

/// Kleuren die met het thema meegaan. Tekst in deze kleuren haalt in beide thema's minstens 4,5:1 op de achtergrond en op een kaart.
extension Color {
    /// Altijd donker, voor wat niet met het thema meegaat: Live Activity, CarPlay en het podium onder de auto.
    static let nightDark = Color(red: 0.03, green: 0.035, blue: 0.05)

    static let night = adaptive(dark: (0.03, 0.035, 0.05, 1), light: (0.95, 0.955, 0.97, 1))
    /// Bovenkant van het verloop op het beginscherm.
    static let nightTop = adaptive(dark: (0.07, 0.09, 0.13, 1), light: (0.88, 0.92, 0.97, 1))
    static let card = adaptive(dark: (1, 1, 1, 0.08), light: (1, 1, 1, 1))
    /// Tweede niveau tekst. De `.secondary` van het systeem is in licht te flets voor kleine letters.
    static let muted = adaptive(dark: (1, 1, 1, 0.8), light: (0.28, 0.29, 0.33, 1))
    static let pilot = adaptive(dark: (0.35, 0.70, 1.0, 1), light: (0.0, 0.38, 0.72, 1))
    static let warning = adaptive(dark: (1.0, 0.72, 0.25, 1), light: (0.56, 0.32, 0.0, 1))
    static let good = adaptive(dark: (0.35, 0.85, 0.55, 1), light: (0.04, 0.43, 0.23, 1))
    static let late = adaptive(dark: (1.0, 0.48, 0.45, 1), light: (0.70, 0.11, 0.09, 1))

    private static func adaptive(dark: (Double, Double, Double, Double), light: (Double, Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let color = traits.userInterfaceStyle == .light ? light : dark
            return UIColor(red: color.0, green: color.1, blue: color.2, alpha: color.3)
        })
    }
}
