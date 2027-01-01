import Foundation
import PoloCore

/// Leest de ZIP-bestanden die je zelf van het portaal van Volkswagen hebt gedownload. Alles blijft in het geheugen.
enum PortalImport {
    struct Result: Equatable, Sendable {
        var values: CarData
        /// Namen zonder waarden, om door te geven als de app het bestand niet kent.
        var files: [String]
        var fields: [String]
        /// Hoeveel bestanden je koos, en hoeveel daarvan niets opleverden.
        var total = 1
        var empty = 0
        var unreadable = 0
        var tooLarge = 0
        var differentCars = false
        /// Alle metingen uit de bestanden, om te bewaren.
        var measurements: [PortalField] = []
    }

    /// Grenzen over alle bestanden samen, zodat het geheugen niet volloopt.
    static let maxArchives = 50
    static let maxTotalBytes = 60 * 1024 * 1024
    static let maxContentBytes = 40 * 1024 * 1024

    enum Failure: Error { case tooMany, tooMuch }

    /// Een kapot of te groot bestand houdt de rest niet tegen. Alleen de grenzen over het geheel geven een fout.
    static func read(_ urls: [URL]) throws -> Result {
        try read(urls.map { url in (name: url.lastPathComponent, load: { try data(at: url) }) })
    }

    /// Bestanden die al binnen zijn, rechtstreeks van het portaal.
    static func read(zips: [Data]) throws -> Result {
        try read(zips.map { zip in (name: "", load: { zip }) })
    }

    private static func read(_ sources: [(name: String, load: () throws -> Data)]) throws -> Result {
        guard sources.count <= maxArchives else { throw Failure.tooMany }
        var archives: [[Data]] = [], names: [String] = []
        var empty = 0, unreadable = 0, tooLarge = 0, bytes = 0, contentBytes = 0
        for source in sources {
            // Het portaal geeft zo een bestand als er niets te melden is.
            if source.name.lowercased().hasSuffix("_no_content_found.zip") {
                empty += 1
                continue
            }
            do {
                let data = try source.load()
                bytes += data.count
                guard bytes <= maxTotalBytes else { throw Failure.tooMuch }
                let archive = try unpack(data)
                contentBytes += archive.files.reduce(0) { $0 + $1.count }
                guard contentBytes <= maxContentBytes else { throw Failure.tooMuch }
                archives.append(archive.files)
                names += archive.names
            } catch let failure as Failure {
                throw failure
            } catch Zip.Failure.tooLarge {
                tooLarge += 1
            } catch {
                unreadable += 1
            }
        }
        var summary = result(archives, names: names)
        summary.total = sources.count
        summary.empty += empty
        summary.unreadable += unreadable
        summary.tooLarge = tooLarge
        return summary
    }

    static func read(_ data: Data) throws -> Result {
        let archive = try unpack(data)
        return result([archive.files], names: archive.names)
    }

    private static func result(_ archives: [[Data]], names: [String]) -> Result {
        let found = PortalData.read(archives: archives)
        var seen: Set<String> = []
        return Result(values: found.values, files: names.filter { seen.insert($0).inserted }, fields: found.fieldNames,
                      empty: found.empty, unreadable: found.unreadable, differentCars: found.differentCars,
                      measurements: found.fields)
    }

    private static func data(at url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Zip.maxFileBytes else { throw Zip.Failure.tooLarge }
        return try Data(contentsOf: url)
    }

    private static func unpack(_ data: Data) throws -> (files: [Data], names: [String]) {
        let entries = try Zip.entries(data)
        var total = 0
        let files = try entries.filter { $0.name.lowercased().hasSuffix(".json") }.map { entry in
            total += entry.size
            guard total <= Zip.maxEntryBytes else { throw Zip.Failure.tooLarge }
            return try content(of: entry, in: data)
        }
        return (files, entries.map { PortalData.redacted($0.name) })
    }

    private static func content(of entry: Zip.Entry, in data: Data) throws -> Data {
        let raw = try Zip.stored(entry, in: data)
        // Deflate in een ZIP is zonder zlib-kop, en dat is wat `.zlib` van Apple verwacht.
        let content = try entry.method == 0 ? raw : ((raw as NSData).decompressed(using: .zlib) as Data)
        guard content.count == entry.size else { throw Zip.Failure.damaged }
        return content
    }
}
