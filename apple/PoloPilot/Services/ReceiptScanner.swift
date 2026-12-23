import Foundation
import PoloCore
import Vision

/// Herkent de tekst van een bon op de iPhone zelf. De foto gaat nergens heen en wordt niet bewaard.
enum ReceiptScanner {
    /// Traag werk: roep dit buiten het hoofdscherm aan.
    static func read(_ pages: [Data]) throws -> Receipt {
        var lines: [String] = []
        for page in pages {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Een taalcorrectie maakt van getallen en merknamen woorden.
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(data: page, options: [:]).perform([request])
            let boxes = (request.results ?? []).compactMap { observation in
                observation.topCandidates(1).first.map {
                    TextBox(text: $0.string, x: observation.boundingBox.minX, midY: observation.boundingBox.midY,
                            height: observation.boundingBox.height)
                }
            }
            lines += ReceiptParser.rows(boxes)
        }
        return ReceiptParser.parse(lines, now: Date(), calendar: .current)
    }
}
