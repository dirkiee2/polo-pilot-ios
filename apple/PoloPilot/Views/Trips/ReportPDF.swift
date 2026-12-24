import PoloCore
import UIKit

/// Het rittenrapport als PDF: A4 liggend, met de tabelkop op elke bladzijde. Mag buiten het hoofdscherm lopen.
enum ReportPDF {
    private static let page = CGRect(x: 0, y: 0, width: 842, height: 595)
    private static let margin: CGFloat = 32
    private static let bottom: CGFloat = 551
    private static let padding: CGFloat = 3
    /// Samen de breedte van de bladzijde zonder marges, in de volgorde van `TaxReport.header`.
    private static let widths: [CGFloat] = [50, 58, 46, 46, 130, 130, 42, 40, 46, 90, 100]

    private enum Block {
        case text(NSAttributedString)
        case row([NSAttributedString], isHeader: Bool)
    }

    /// Schrijft PDF en CSV naar een tijdelijke map om te delen.
    static func files(for report: TaxReport) throws -> (pdf: URL, csv: URL) {
        let name = "Rittenrapport \(report.periodText())"
        let pdf = URL.temporaryDirectory.appending(path: name + ".pdf"), csv = URL.temporaryDirectory.appending(path: name + ".csv")
        try render(report).write(to: pdf, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try Data(report.csv().utf8).write(to: csv, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return (pdf, csv)
    }

    static func render(_ report: TaxReport) -> Data {
        let pages = paginate(blocks(report))
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for (index, items) in pages.enumerated() {
                context.beginPage()
                for item in items { draw(item.block, at: item.y, height: item.height, in: context.cgContext) }
                let footer = text("Bladzijde \(index + 1) van \(pages.count)  ·  \(report.vehicle.plate)  ·  \(report.periodText())", size: 8)
                footer.draw(with: CGRect(x: margin, y: page.height - 30, width: page.width - 2 * margin, height: 12),
                            options: .usesLineFragmentOrigin, context: nil)
            }
        }
    }

    private static func blocks(_ report: TaxReport) -> [Block] {
        let vehicle = report.vehicle
        func known(_ value: String) -> String { value.isEmpty ? "onbekend" : value }
        func km(_ value: Double) -> String { "\(Dutch.number(value, decimals: 1)) km" }
        let from = vehicle.availableFrom.map { Dutch.day($0) } ?? "onbekend"
        let until = vehicle.availableUntil.map { Dutch.day($0) } ?? "heden"
        let totals = "Zakelijk \(km(report.businessKm))   Privé \(km(report.personalKm)) (waarvan omgereden \(km(report.detourKm)))   Totaal \(km(report.totalKm))"
        var result: [Block] = [
            .text(text("Rittenregistratie \(report.periodText())", size: 16, bold: true)),
            .text(text("Merk: \(known(vehicle.brand))   Type: \(known(vehicle.model))   Kenteken: \(known(vehicle.plate))", size: 10)),
            .text(text("Beschikking over de auto: \(from) tot en met \(until)", size: 10)),
            .text(text(totals, size: 10, bold: true)),
        ]
        var warnings: [String] = []
        if !report.missingVehicle.isEmpty { warnings.append("Ontbreekt bij de auto: \(report.missingVehicle.joined(separator: ", ")).") }
        if !report.incompleteTrips.isEmpty { warnings.append("Ritten met ontbrekende gegevens: \(report.incompleteTrips.count).") }
        if !report.issues.isEmpty { warnings.append("Kilometerstanden die niet aansluiten: \(report.issues.count), zie het einde.") }
        if !warnings.isEmpty { result.append(.text(text("Let op. " + warnings.joined(separator: " "), size: 9, bold: true))) }
        result.append(.text(text("* Niet van de kilometerteller: een schatting uit GPS of zelf ingevuld. ± Een stand met dit teken is een schatting volgens GPS, vanaf de laatste echte kilometerstand. Gemaakt met Polo Pilot. Je blijft zelf verantwoordelijk voor de juistheid.", size: 8)))
        result.append(row(TaxReport.header, isHeader: true))
        result += report.trips.map { row(TaxReport.cells($0, stands: report.estimates[$0.id])) }
        result.append(.text(text(totals, size: 10, bold: true)))
        if !report.issues.isEmpty {
            result.append(.text(text("Kilometerstanden die niet aansluiten", size: 11, bold: true)))
            result += report.issues.map { issue -> Block in
                let what = switch issue.kind {
                case .gap(let km): "\(km) km ontbreekt"
                case .overlap(let km): "\(km) km overlap"
                case .decreasing: "eindstand lager dan beginstand"
                }
                return .text(text("\(Dutch.day(issue.fromDate)) tot \(Dutch.day(issue.toDate)): \(what) (stand \(issue.fromOdometer) en \(issue.toOdometer)).", size: 9))
            }
        }
        return result
    }

    private static func row(_ cells: [String], isHeader: Bool = false) -> Block {
        .row(cells.map { text($0, size: 8, bold: isHeader) }, isHeader: isHeader)
    }

    private static func text(_ string: String, size: CGFloat, bold: Bool = false) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
            .foregroundColor: UIColor.black,
        ])
    }

    private static func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    private static func height(_ block: Block) -> CGFloat {
        switch block {
        case .text(let text):
            return height(text, width: page.width - 2 * margin) + 5
        case .row(let cells, _):
            let tallest = zip(cells, widths).map { height($0.0, width: $0.1 - 2 * padding) }.max() ?? 0
            // Een heel lange notitie wordt afgekapt; in de CSV staat hij helemaal.
            return min(tallest, 300) + 2 * padding
        }
    }

    /// Verdeelt de blokken over bladzijden. Loopt de tabel door, dan komt de kop er opnieuw boven.
    private static func paginate(_ blocks: [Block]) -> [[(block: Block, y: CGFloat, height: CGFloat)]] {
        var pages: [[(block: Block, y: CGFloat, height: CGFloat)]] = [[]]
        var y = margin
        var header: Block?
        for block in blocks {
            let size = height(block)
            if y + size > bottom, !pages[pages.count - 1].isEmpty {
                pages.append([])
                y = margin
                if case .row(_, false) = block, let header {
                    let size = height(header)
                    pages[pages.count - 1].append((header, y, size))
                    y += size
                }
            }
            if case .row(_, true) = block { header = block }
            pages[pages.count - 1].append((block, y, size))
            y += size
        }
        return pages
    }

    private static func draw(_ block: Block, at y: CGFloat, height: CGFloat, in context: CGContext) {
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
        switch block {
        case .text(let text):
            text.draw(with: CGRect(x: margin, y: y, width: page.width - 2 * margin, height: height), options: options, context: nil)
        case .row(let cells, let isHeader):
            var x = margin
            for (cell, width) in zip(cells, widths) {
                cell.draw(with: CGRect(x: x + padding, y: y + padding, width: width - 2 * padding, height: height - 2 * padding),
                          options: options, context: nil)
                x += width
            }
            context.setStrokeColor((isHeader ? UIColor.black : UIColor.lightGray).cgColor)
            context.setLineWidth(0.5)
            context.move(to: CGPoint(x: margin, y: y + height))
            context.addLine(to: CGPoint(x: x, y: y + height))
            context.strokePath()
        }
    }
}
