import CoreMotion
import PoloCore
import SwiftUI

/// De auto als hologram: zweeft op een spiegelende vloer, kantelt met de iPhone mee en vangt licht.
struct CarView: View {
    /// Eigen, uitgeknipte foto. Zonder foto staat de meegeleverde Polo er.
    let photo: UIImage?
    let isDriving: Bool
    /// Op het beginscherm lager, zodat bereik en knoppen in beeld passen.
    var maxHeight: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasArrived = false
    @State private var lightsOn = false
    @State private var tilt = Tilt()

    private static let glow = Color(red: 0.45, green: 0.78, blue: 1.0)

    /// In schermafdrukken staat de auto er meteen.
    private static var isStill: Bool {
        #if DEBUG
        Demo.screen != nil
        #else
        false
        #endif
    }

    var body: some View {
        let picture = photo.map(Image.init(uiImage:)) ?? Image(.polo)
        let isShown = hasArrived || reduceMotion || Self.isStill
        // Het hologram mengt licht bij (`plusLighter`) en valt op wit weg. Daarom staat de auto in licht op een donker podium.
        let onStage = colorScheme == .light
        VStack(spacing: 0) {
            car(picture)
                .frame(maxHeight: maxHeight)
                .rotation3DEffect(.degrees(tilt.x * 10), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                .rotation3DEffect(.degrees(tilt.y * -4), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
                .background(alignment: .bottom) { floor }
            picture.resizable().scaledToFit()
                .scaleEffect(y: -1)
                .frame(height: 46, alignment: .top).clipped()
                .mask(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom))
                .blur(radius: 1.5)
                .offset(x: tilt.x * 6, y: -6)
        }
        .padding(.horizontal, onStage ? 12 : 0)
        .padding(.vertical, onStage ? 16 : 0)
        .background {
            if onStage {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [Color(red: 0.11, green: 0.15, blue: 0.22), .nightDark], startPoint: .top, endPoint: .bottom))
            }
        }
        .environment(\.colorScheme, .dark)
        .scaleEffect(isShown ? 1 : 0.86)
        .opacity(isShown ? 1 : 0)
        .onAppear {
            withAnimation(.spring(duration: 1.1, bounce: 0.15)) { hasArrived = true }
            withAnimation(.easeOut(duration: 0.5).delay(reduceMotion ? 0 : 0.8)) { lightsOn = true }
            if !reduceMotion { tilt.start() }
        }
        // Een rit loopt op de achtergrond door; de sensor hoeft dat niet.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !reduceMotion { tilt.start() } else { tilt.stop() }
        }
        .onDisappear { tilt.stop() }
        .accessibilityElement()
        .accessibilityLabel(photo == nil ? "Zilveren Volkswagen Polo" : "Foto van je auto")
    }

    private func car(_ picture: Image) -> some View {
        picture.resizable().scaledToFit()
            .overlay {
                if photo == nil {
                    Image(.poloLicht).resizable().scaledToFit().blendMode(.plusLighter).opacity(lightsOn || Self.isStill ? 1 : 0)
                }
            }
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                        // Onderweg glijdt het licht vaker over de auto.
                        let period = isDriving ? 1.6 : 6.0
                        let phase = min(1, context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / 1.6)
                        GeometryReader { frame in
                            LinearGradient(colors: [.clear, Self.glow.opacity(0.25), .white.opacity(0.65), Self.glow.opacity(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: frame.size.width * 0.3, height: frame.size.height * 1.6)
                                .rotationEffect(.degrees(18))
                                .offset(x: frame.size.width * (phase * 1.7 - 0.5), y: -frame.size.height * 0.3)
                        }
                    }
                    .blendMode(.plusLighter)
                    .mask { picture.resizable().scaledToFit() }
                }
            }
            .compositingGroup()
            .shadow(color: Self.glow.opacity(0.35), radius: 14)
    }

    private var floor: some View {
        ZStack {
            Ellipse().fill(Self.glow.opacity(0.22)).blur(radius: 26).frame(height: 70)
            Ellipse().strokeBorder(Self.glow.opacity(0.35), lineWidth: 1).frame(height: 58)
            Ellipse().fill(.black.opacity(0.7)).blur(radius: 10).frame(height: 26).padding(.horizontal, 30)
        }
        .offset(y: 24)
    }
}

/// Stand van de iPhone ten opzichte van hoe je hem vasthield, elk tussen -1 en 1.
@MainActor @Observable
private final class Tilt {
    private(set) var x = 0.0
    private(set) var y = 0.0
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var rest: (roll: Double, pitch: Double)?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let roll = motion.attitude.roll, pitch = motion.attitude.pitch
            MainActor.assumeIsolated { self?.update(roll: roll, pitch: pitch) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        rest = nil
    }

    private func update(roll: Double, pitch: Double) {
        guard let rest else {
            rest = (roll, pitch)
            return
        }
        // De ruststand schuift langzaam mee, zodat de auto weer recht komt te staan.
        self.rest = (rest.roll + (roll - rest.roll) * 0.02, rest.pitch + (pitch - rest.pitch) * 0.02)
        x += (max(-1, min(1, (roll - rest.roll) * 2)) - x) * 0.2
        y += (max(-1, min(1, (pitch - rest.pitch) * 2)) - y) * 0.2
    }
}

struct PlateView: View {
    let plate: String

    var body: some View {
        HStack(spacing: 0) {
            Text("NL").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 3)
                .background(Color(red: 0, green: 0.2, blue: 0.6))
            Text(LicensePlate.formatted(plate)).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(.black).padding(.horizontal, 8)
        }
        .frame(height: 28)
        .background(Color(red: 1.0, green: 0.80, blue: 0.10))
        .clipShape(.rect(cornerRadius: 5))
        .accessibilityElement()
        .accessibilityLabel("Kenteken \(LicensePlate.formatted(plate))")
    }
}
