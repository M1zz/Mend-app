import Testing
import UIKit
@testable import Mend

/// Runs the real on-device text recognition on a rendered medicine bag.
@Suite struct BagScannerTests {
    private func renderBag() -> UIImage {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            func draw(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 34) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: UIColor.black,
                ])
            }
            draw("튼튼약국", x: 60, y: 40, size: 48)
            draw("환자명: 홍길동", x: 60, y: 130)
            draw("조제일자: 2026-12-20", x: 600, y: 130)
            draw("약품명", x: 60, y: 230); draw("1회투약량", x: 560, y: 230); draw("1일투여횟수", x: 760, y: 230); draw("총투약일수", x: 980, y: 230)
            let rows = [("타이레놀정500mg", "1", "3", "3"), ("코대원에스시럽", "20ml", "3", "3"), ("슈다페드정", "0.5", "2", "5")]
            for (i, row) in rows.enumerated() {
                let y = CGFloat(320 + i * 110)
                draw(row.0, x: 60, y: y); draw(row.1, x: 600, y: y); draw(row.2, x: 820, y: y); draw(row.3, x: 1040, y: y)
            }
            draw("식후 30분에 복용하세요", x: 60, y: 700)
        }
    }

    @Test func readsARenderedBag() async throws {
        let rows = try await BagScanner.rows(in: renderBag())
        let scan = PrescriptionParser.parse(rows: rows)
        let comment = Comment(rawValue: rows.joined(separator: "\n"))
        #expect(scan.pharmacy == "튼튼약국", comment)
        #expect(scan.issuedAt.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
                == DateComponents(year: 2026, month: 12, day: 20), comment)
        #expect(scan.drugs.count == 3, comment)
        #expect(scan.drugs.first?.timesPerDay == 3, comment)
        #expect(scan.drugs.last?.days == 5, comment)
        #expect(scan.drugs.map(\.name).contains { $0.contains("타이레놀") }, comment)
    }
}
