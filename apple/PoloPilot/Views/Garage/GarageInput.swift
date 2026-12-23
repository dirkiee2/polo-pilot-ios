import PhotosUI
import PoloCore
import SwiftUI

enum GarageInput {
    /// Een getal terug in een invoerveld, zonder punten voor duizendtallen.
    static func text(_ value: Double, decimals: Int = 2) -> String {
        Dutch.number(value, decimals: decimals).replacingOccurrences(of: ".", with: "")
    }
}

/// Een foto uit je bibliotheek of een PDF uit Bestanden.
struct AttachmentButtons: View {
    let add: (PendingAttachment) -> Void
    @State private var picked: PhotosPickerItem?
    @State private var isImporting = false
    @State private var message: String?

    var body: some View {
        Group {
            PhotosPicker(selection: $picked, matching: .images) { Label("Voeg een foto toe", systemImage: "photo.badge.plus") }
                // Niet op de groep: die zou de foto per regel nog eens toevoegen.
                .onChange(of: picked) { Task { await usePhoto() } }
            Button("Voeg een PDF toe", systemImage: "doc.badge.plus") { isImporting = true }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf]) { result in
                    if case .success(let url) = result { importPDF(url) }
                }
            if let message { Text(message).foregroundStyle(Color.warning) }
        }
    }

    private func importPDF(_ url: URL) {
        message = nil
        do {
            add(try Attachments.pdf(url))
        } catch Attachments.Failure.tooLarge {
            message = "Deze PDF is groter dan 15 MB."
        } catch {
            message = "Deze PDF is niet te openen."
        }
    }

    private func usePhoto() async {
        guard let item = picked else { return }
        message = nil
        defer { picked = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let photo = Attachments.photo(data) else {
            message = "Deze foto is niet te openen."
            return
        }
        add(photo)
    }
}
