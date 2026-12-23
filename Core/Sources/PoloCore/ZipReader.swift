import Foundation

/// Leest de inhoudsopgave van een ZIP in het geheugen. Er wordt nooit iets naar een pad uit het bestand geschreven.
/// Uitpakken van deflate gebeurt in de app.
public enum Zip {
    public struct Entry: Equatable, Sendable {
        public var name: String
        /// 0 is onverpakt, 8 is deflate.
        public var method: Int
        public var size: Int
        var compressedSize: Int
        var headerOffset: Int
    }

    public enum Failure: Error, Equatable { case notZip, damaged, tooLarge, unsupported }

    public static let maxFileBytes = 20 * 1024 * 1024
    public static let maxEntries = 500
    public static let maxEntryBytes = 10 * 1024 * 1024

    public static func entries(_ data: Data) throws -> [Entry] {
        guard data.count <= maxFileBytes else { throw Failure.tooLarge }
        let bytes = rebased(data)
        // Het slotblok staat achteraan, met hooguit 65535 bytes commentaar erachter.
        guard bytes.count >= 22,
              let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 22 - 65_535), by: -1)
                  .first(where: { number(bytes, $0, 4) == 0x0605_4b50 })
        else { throw Failure.notZip }
        guard let count = number(bytes, end + 10, 2), var offset = number(bytes, end + 16, 4) else { throw Failure.damaged }
        // ZIP64 gebruikt het portaal niet voor zulke kleine bestanden.
        guard count != 0xFFFF, offset != 0xFFFF_FFFF else { throw Failure.unsupported }
        guard count <= maxEntries else { throw Failure.tooLarge }
        var result: [Entry] = []
        for _ in 0..<count {
            guard number(bytes, offset, 4) == 0x0201_4b50,
                  let flags = number(bytes, offset + 8, 2), let method = number(bytes, offset + 10, 2),
                  let compressed = number(bytes, offset + 20, 4), let size = number(bytes, offset + 24, 4),
                  let nameLength = number(bytes, offset + 28, 2), let extra = number(bytes, offset + 30, 2),
                  let comment = number(bytes, offset + 32, 2), let header = number(bytes, offset + 42, 4),
                  offset + 46 + nameLength <= bytes.count
            else { throw Failure.damaged }
            // Versleuteld of een andere verpakking kan de app niet lezen.
            guard flags & 1 == 0, method == 0 || method == 8 else { throw Failure.unsupported }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            result.append(Entry(name: name, method: method, size: size, compressedSize: compressed, headerOffset: header))
            offset += 46 + nameLength + extra + comment
        }
        return result
    }

    /// De bytes zoals ze in het bestand staan, dus bij deflate nog verpakt.
    public static func stored(_ entry: Entry, in data: Data) throws -> Data {
        guard entry.size <= maxEntryBytes, entry.compressedSize <= maxEntryBytes else { throw Failure.tooLarge }
        let bytes = rebased(data)
        let offset = entry.headerOffset
        guard number(bytes, offset, 4) == 0x0403_4b50,
              let nameLength = number(bytes, offset + 26, 2), let extra = number(bytes, offset + 28, 2)
        else { throw Failure.damaged }
        let start = offset + 30 + nameLength + extra
        guard start + entry.compressedSize <= bytes.count else { throw Failure.damaged }
        return Data(bytes[start..<(start + entry.compressedSize)])
    }

    /// Een uitsnede van `Data` telt niet vanaf 0.
    private static func rebased(_ data: Data) -> Data { data.startIndex == 0 ? data : Data([UInt8](data)) }

    /// Little endian. `nil` buiten het bestand. Alleen voor `Data` die bij 0 begint.
    private static func number(_ data: Data, _ offset: Int, _ length: Int) -> Int? {
        guard offset >= 0, offset + length <= data.count else { return nil }
        return (0..<length).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
    }
}
