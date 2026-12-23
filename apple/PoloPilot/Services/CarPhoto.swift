import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// Knipt de auto uit een foto. Dat gebeurt op de iPhone zelf.
enum CarPhoto {
    /// PNG met doorzichtige achtergrond, of `nil` als er geen onderwerp te vinden is.
    static func cutout(_ data: Data) -> Data? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let scale = min(1, 1600 / max(image.extent.width, image.extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let picture = context.createCGImage(small, from: small.extent), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: picture)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        return context.pngRepresentation(of: CIImage(cvPixelBuffer: buffer), format: .RGBA8, colorSpace: space)
    }
}
