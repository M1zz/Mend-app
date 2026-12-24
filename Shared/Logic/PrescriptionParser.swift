import Foundation

// Reads the text of a pharmacy medicine bag (약봉지) into structured fields.
// Pure transcription of what is printed: nothing here computes or suggests a dose.
// The result is always shown to the user for correction before it is saved.

struct ScannedDrug: Equatable, Sendable {
    var name: String
    /// Amount per dose exactly as printed, e.g. "1정", "5ml", "0.5".
    var amountPerDose: String = ""
    var timesPerDay: Int? = nil
    var days: Int? = nil
}

struct ScannedPrescription: Equatable, Sendable {
    var issuedAt: Date? = nil
    var pharmacy: String = ""
    var drugs: [ScannedDrug] = []
}

enum PrescriptionSchedule {
    /// Last calendar day covered by a course that starts on `start` and lasts `days` days.
    static func endDate(start: Date, days: Int, calendar: Calendar = .current) -> Date {
        let s = calendar.startOfDay(for: start)
        return calendar.date(byAdding: .day, value: max(days, 1) - 1, to: s) ?? s
    }

    static func isActive(start: Date, days: Int, on day: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.startOfDay(for: day)
        return d >= calendar.startOfDay(for: start) && d <= endDate(start: start, days: days, calendar: calendar)
    }

    /// Days left including today; 0 when the course is over or has not started.
    static func daysLeft(start: Date, days: Int, on day: Date, calendar: Calendar = .current) -> Int {
        guard isActive(start: start, days: days, on: day, calendar: calendar) else { return 0 }
        let end = endDate(start: start, days: days, calendar: calendar)
        return (calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: end).day ?? 0) + 1
    }
}

enum PrescriptionParser {
    /// - Parameter rows: text rows top to bottom; cells of one printed row joined by spaces.
    static func parse(rows: [String], calendar: Calendar = .current) -> ScannedPrescription {
        let rows = rows.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var result = ScannedPrescription()
        result.issuedAt = issueDate(in: rows, calendar: calendar)
        result.pharmacy = pharmacy(in: rows)

        let sheetDays = rows.lazy.compactMap { firstInt($0, #"(?:총\s*투약\s*일수|투약\s*일수)\D{0,4}(\d{1,3})"#) }.first
            ?? rows.lazy.compactMap { firstInt($0, #"(\d{1,3})\s*일\s*분"#) }.first

        for row in rows {
            guard var drug = drug(in: row) else { continue }
            if drug.days == nil { drug.days = sheetDays }
            if !result.drugs.contains(where: { $0.name == drug.name }) { result.drugs.append(drug) }
        }
        return result
    }

    // MARK: Date

    private static let datePattern = #"(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})"#

    static func issueDate(in rows: [String], calendar: Calendar = .current) -> Date? {
        func date(_ row: String) -> Date? {
            guard let m = groups(row, datePattern), let y = Int(m[0]), let mo = Int(m[1]), let d = Int(m[2]),
                  (1...12).contains(mo), (1...31).contains(d) else { return nil }
            return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: 12))
        }
        let keywords = ["조제", "처방", "발행", "교부", "투약일"]
        let avoid = ["생년", "유효", "사용기한", "유통"]
        let dated = rows.filter { row in !avoid.contains { row.contains($0) } }
        return dated.first { row in keywords.contains { row.contains($0) } && date(row) != nil }.flatMap(date)
            ?? dated.lazy.compactMap(date).first
    }

    // MARK: Pharmacy

    static func pharmacy(in rows: [String]) -> String {
        for row in rows {
            guard let m = groups(row, #"([가-힣A-Za-z0-9]{1,15}\s?약국)"#) else { continue }
            let name = m[0].trimmingCharacters(in: .whitespaces)
            if name != "약국" { return name }
        }
        return ""
    }

    // MARK: Drug rows

    private static let headerWords = [
        "약품명", "투약량", "투여", "환자", "성명", "조제", "약국", "전화", "영수", "금액", "부담", "주소",
        "사업자", "약사", "복약", "처방전", "교부", "합계", "보험", "카드", "현금", "TEL", "Tel", "FAX"
    ]

    /// Dosage forms and strength units that mark a product name.
    private static let formPattern =
        #"(정|캡슐|캅셀|시럽|현탁액|액|산|과립|연고|크림|겔|로션|점안액|패취|패치|좌제|스프레이|흡입제|주|[0-9](mg|mcg|㎎|밀리그램|mL|ml|㎖|g|%))"#

    private static let numberToken = #"^(\d+(?:\.\d+)?)(정|캡슐|캅셀|포|ml|mL|cc|회|일|일분|T|C|개|병|통)?$"#

    static func drug(in row: String) -> ScannedDrug? {
        guard !headerWords.contains(where: { row.contains($0) }) else { return nil }
        let tokens = row.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "|" }).map(String.init)

        // The name runs up to the first standalone number ("1", "0.5", "1정", "3회", "3일분").
        var nameTokens: [String] = []
        var rest: [String] = []
        for (i, token) in tokens.enumerated() {
            if !nameTokens.isEmpty, groups(token, numberToken) != nil || token.hasPrefix("1일") || token.hasPrefix("1회") {
                rest = Array(tokens[i...])
                break
            }
            nameTokens.append(token)
        }
        let name = nameTokens.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "·•-*[]()※ ").union(.whitespaces))
        guard name.count >= 2, name.count <= 40,
              name.range(of: "[가-힣A-Za-z]", options: .regularExpression) != nil,
              name.range(of: formPattern, options: .regularExpression) != nil else { return nil }

        var drug = ScannedDrug(name: name)
        let tail = rest.joined(separator: " ")

        // Sentence style: "1회 1정 1일 3회 3일분"
        if let m = groups(tail, #"1\s*회\s*(\d+(?:\.\d+)?\s*(?:정|캡슐|캅셀|포|ml|mL|cc|개)?)"#) {
            drug.amountPerDose = m[0].replacingOccurrences(of: " ", with: "")
        }
        drug.timesPerDay = firstInt(tail, #"1\s*일\s*(\d{1,2})\s*회"#) ?? firstInt(tail, #"하루\s*(\d{1,2})\s*[번회]"#)
        drug.days = firstInt(tail, #"(\d{1,3})\s*일\s*분"#)
        if drug.timesPerDay != nil || drug.days != nil || !drug.amountPerDose.isEmpty { return drug }

        // Table style: amount per dose, times per day, total days.
        let numbers = rest.compactMap { token -> (text: String, value: Double)? in
            guard let m = groups(token, numberToken), let v = Double(m[0]) else { return nil }
            return (token, v)
        }
        guard !numbers.isEmpty else { return rest.isEmpty ? nil : drug }
        drug.amountPerDose = numbers[0].text
        if numbers.count >= 2, numbers[1].value >= 1, numbers[1].value <= 12 { drug.timesPerDay = Int(numbers[1].value) }
        if numbers.count >= 3, numbers[2].value >= 1, numbers[2].value <= 365 { drug.days = Int(numbers[2].value) }
        return drug
    }

    // MARK: Regex helpers

    /// Capture groups of the first match (empty strings for groups that did not take part).
    private static func groups(_ text: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { i in
            Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }

    private static func firstInt(_ text: String, _ pattern: String) -> Int? {
        groups(text, pattern)?.first.flatMap(Int.init)
    }
}

// MARK: - Rows from recognized text

/// One recognized text fragment with its position (unit square, origin at the bottom left, as Vision reports it).
struct TextCell: Equatable, Sendable {
    var text: String
    var minX: Double
    var midY: Double
    var height: Double
}

enum TextRowGrouper {
    /// Joins fragments printed on the same line (table cells) into one row, top to bottom, left to right.
    static func rows(_ cells: [TextCell]) -> [String] {
        var rows: [[TextCell]] = []
        for cell in cells.sorted(by: { $0.midY > $1.midY }) {
            if let last = rows.last, let anchor = last.first,
               abs(anchor.midY - cell.midY) < min(anchor.height, cell.height) * 0.6 {
                rows[rows.count - 1].append(cell)
            } else {
                rows.append([cell])
            }
        }
        return rows.map { $0.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ") }
    }
}

// MARK: - Editable draft (what the review screen shows)

struct DrugDraft: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    var amountPerDose = ""
    /// 0 = not printed / not entered. Never guessed.
    var timesPerDay = 0
    var days = 0
}

struct PrescriptionDraft: Equatable, Sendable {
    var issuedAt = Date()
    var pharmacy = ""
    var drugs: [DrugDraft] = []
    var photo: Data? = nil

    init() {}

    init(scan: ScannedPrescription, photo: Data?, now: Date = .now) {
        issuedAt = scan.issuedAt ?? now
        pharmacy = scan.pharmacy
        drugs = scan.drugs.map {
            DrugDraft(name: $0.name, amountPerDose: $0.amountPerDose, timesPerDay: $0.timesPerDay ?? 0, days: $0.days ?? 0)
        }
        self.photo = photo
    }

    var cleanedDrugs: [DrugDraft] {
        drugs.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var longestCourseDays: Int { cleanedDrugs.map(\.days).max() ?? 0 }
}
