import Foundation
import PoloCore

/// Leest de ZIP die je zelf van het portaal van Volkswagen hebt gedownload. Alles blijft in het geheugen.
enum PortalImport {
    struct Result: Equatable, Sendable {
        var values: CarData
        /// Namen zonder waarden, om door te geven als de app het bestand niet kent.
        var files: [String]
        var fields: [String]
    }

    static func read(_ url: URL) throws -> Result {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Zip.maxFileBytes else { throw Zip.Failure.tooLarge }
        return try read(Data(contentsOf: url))
    }

    static func read(_ data: Data) throws -> Result {
        let entries = try Zip.entries(data)
        var total = 0
        let files = try entries.filter { $0.name.lowercased().hasSuffix(".json") }.map { entry in
            total += entry.size
            guard total <= Zip.maxEntryBytes else { throw Zip.Failure.tooLarge }
            return try content(of: entry, in: data)
        }
        let found = PortalData.read(files)
        return Result(values: found.values, files: entries.map { PortalData.redacted($0.name) }, fields: found.fieldNames)
    }

    private static func content(of entry: Zip.Entry, in data: Data) throws -> Data {
        let raw = try Zip.stored(entry, in: data)
        // Deflate in een ZIP is zonder zlib-kop, en dat is wat `.zlib` van Apple verwacht.
        let content = try entry.method == 0 ? raw : ((raw as NSData).decompressed(using: .zlib) as Data)
        guard content.count == entry.size else { throw Zip.Failure.damaged }
        return content
    }
}
