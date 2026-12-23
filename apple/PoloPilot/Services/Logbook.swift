import Foundation

/// Klein technisch logboek om een fout uit de auto te onderzoeken.
/// Een gebeurtenis is vaste tekst met hooguit een foutcode. Plaatsen, kenteken, standen en notities kunnen er zo niet in komen.
struct Logbook: Sendable {
    let file: URL
    var maxBytes = 200_000
    /// Eén rij, zodat regels in volgorde blijven en het hoofdscherm niet op de schijf wacht.
    private let queue = DispatchQueue(label: "nl.polopilot.logboek", qos: .utility)

    init(file: URL) { self.file = file }

    func log(_ event: StaticString, code: Int? = nil) {
        let time = Date(), text = event.description + (code.map { " (\($0))" } ?? "")
        queue.async { [file, maxBytes] in Self.append("\(time.ISO8601Format()) \(text)\n", to: file, maxBytes: maxBytes) }
    }

    /// Wacht tot alles is weggeschreven.
    func flush() { queue.sync {} }

    private static func append(_ line: String, to file: URL, maxBytes: Int) {
        // Een logboek dat niet lukt, mag nooit iets anders hinderen.
        var data = Data()
        if FileManager.default.fileExists(atPath: file.path) {
            // Niet te lezen is iets anders dan leeg: dan niet overschrijven.
            guard let old = try? Data(contentsOf: file) else { return }
            data = old
        }
        data.append(Data(line.utf8))
        if data.count > maxBytes {
            // De oudste helft weg, vanaf een hele regel.
            let rest = data.dropFirst(data.count / 2)
            data = Data(rest.drop { $0 != UInt8(ascii: "\n") }.dropFirst())
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
