import PhotosUI
import PoloCore
import SwiftUI
import VisionKit

/// Bovenaan het tankformulier: een foto kiezen of de bon scannen, en zien wat er nog na te kijken is.
struct ReceiptSection: View {
    let receipt: Receipt?
    let read: (Receipt) -> Void
    @State private var picked: PhotosPickerItem?
    @State private var isScanning = false
    @State private var isReading = false
    @State private var message: String?

    var body: some View {
        Section {
            if VNDocumentCameraViewController.isSupported {
                Button("Scan de bon", systemImage: "doc.viewfinder") { isScanning = true }
                    .fullScreenCover(isPresented: $isScanning) {
                        DocumentScanner { pages in
                            isScanning = false
                            if let pages { Task { await recognize(pages) } } else { message = "Scannen lukt niet. Kies een foto." }
                        }
                        .ignoresSafeArea()
                    }
            }
            PhotosPicker(selection: $picked, matching: .images) { Label("Kies een foto van de bon", systemImage: "photo") }
                .onChange(of: picked) { Task { await usePhoto() } }
            if isReading { ProgressView("Bon lezen") }
            if let message { Text(message).foregroundStyle(Color.warning) }
            if let receipt, !receipt.isEmpty { checks(receipt) }
        } footer: {
            Text("De foto wordt niet bewaard en blijft op je iPhone.")
        }
        .disabled(isReading)
    }

    @ViewBuilder private func checks(_ receipt: Receipt) -> some View {
        Text("Ingevuld vanaf de bon. Controleer alles en tik dan op Bewaar.")
        let missing = [receipt.liters == nil ? "liters" : nil, receipt.total == nil ? "bedrag" : nil, receipt.date == nil ? "datum" : nil]
            .compactMap { $0 }
        if !missing.isEmpty { warning("Niet gevonden: \(list(missing)). Vul dit zelf in.") }
        let doubtful = [receipt.uncertain.contains(.liters) ? "liters" : nil, receipt.uncertain.contains(.total) ? "bedrag" : nil,
                        receipt.uncertain.contains(.date) ? "tijd" : nil].compactMap { $0 }
        if !doubtful.isEmpty { warning("Onzeker: \(list(doubtful)). Kijk op de bon.") }
        if let total = receipt.receiptTotal {
            Text("Het eindbedrag op de bon is \(Dutch.euro(total)). Hier staat alleen de brandstof.")
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
    }

    private func list(_ words: [String]) -> String {
        words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " en " + (words.last ?? "")
    }

    private func usePhoto() async {
        guard let item = picked else { return }
        defer { picked = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            message = "Deze foto is niet te openen."
            return
        }
        await recognize([data])
    }

    private func recognize(_ pages: [Data]) async {
        // Leeg betekent dat je het scannen hebt geannuleerd.
        guard !pages.isEmpty else { return }
        message = nil
        isReading = true
        defer { isReading = false }
        let result = try? await Task.detached { try ReceiptScanner.read(pages) }.value
        guard let result, !result.isEmpty else {
            message = "Op deze foto is geen tankbon te lezen. Vul de gegevens zelf in."
            return
        }
        read(result)
    }
}

/// De documentscanner van het systeem. `nil` bij een fout, een lege lijst bij annuleren.
private struct DocumentScanner: UIViewControllerRepresentable {
    let done: ([Data]?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        private let done: ([Data]?) -> Void

        init(done: @escaping ([Data]?) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) { done(nil) }
    }
}
