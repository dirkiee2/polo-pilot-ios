#if DEBUG
import PoloCore
import SwiftUI

/// Alleen voor schermafdrukken: de auto-widget op ware grootte, met de maten van een gewone iPhone.
struct WidgetGallery: View {
    @Environment(TripController.self) private var controller

    var body: some View {
        let now = Date()
        let last = controller.trips.first.map { LastTrip(km: $0.distanceKm, endedAt: $0.endedAt ?? $0.startedAt) }
        let snapshot = controller.widgetSnapshot(WidgetSnapshot(last: last), now: now)
        ScrollView {
            VStack(spacing: 16) {
                home(CarMediumView(snapshot: snapshot, now: now), height: 158)
                home(CarLargeView(snapshot: snapshot, now: now), height: 354)
                VStack(spacing: 10) {
                    CarInlineView(snapshot: snapshot).font(.subheadline.weight(.semibold))
                    HStack(spacing: 16) {
                        CarCircularView(snapshot: snapshot).frame(width: 72, height: 72)
                            .background(.white.opacity(0.12), in: .circle)
                        CarRectangularView(snapshot: snapshot, now: now).frame(width: 160, height: 72)
                    }
                }
                .foregroundStyle(.white)
                .padding(16)
                .frame(width: 338)
                // Het toegangsscherm: wit op een foto.
                .background(LinearGradient(colors: [.indigo, .black], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 24))
                .environment(\.colorScheme, .dark)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Color.gray)
    }

    private func home(_ content: some View, height: CGFloat) -> some View {
        content.padding(16).frame(width: 338, height: height).background(Color.night, in: .rect(cornerRadius: 24))
    }
}
#endif
