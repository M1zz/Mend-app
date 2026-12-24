import Foundation
import Testing
@testable import Mend

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return c
}()

private func date(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func temp(_ c: Double, at d: Date) -> LogPoint { LogPoint(date: d, kind: .temperature, temperatureC: c) }
private func med(_ name: String, at d: Date, every h: Double? = nil, reducer: Bool = true) -> LogPoint {
    LogPoint(date: d, kind: .medication, medicationName: name, minIntervalHours: h, isFeverReducer: reducer)
}

@Suite struct FeverFreeTests {
    let rule = FeverFreeRule(thresholdC: 38.0, requiredHours: 24)

    @Test func noFever() {
        let s = FeverFreeCalculator.status(points: [temp(37.2, at: date(1))], rule: rule, now: date(2))
        #expect(s == .noFeverRecorded)
    }

    @Test func currentlyFebrile() {
        let s = FeverFreeCalculator.status(points: [temp(38.5, at: date(1, 8))], rule: rule, now: date(1, 9))
        #expect(s == .febrile(lastReadingAt: date(1, 8)))
    }

    @Test func reducerRestartsClock() {
        let points = [temp(38.6, at: date(1, 8)), med("Ibuprofen", at: date(1, 10)), temp(37.1, at: date(1, 12))]
        let s = FeverFreeCalculator.status(points: points, rule: rule, now: date(2, 9))
        #expect(s == .counting(since: date(1, 10), readyAt: date(2, 10)))
    }

    @Test func nonReducerDoesNotRestartClock() {
        let points = [temp(38.6, at: date(1, 8)), med("Amoxicillin", at: date(1, 10), reducer: false), temp(37.1, at: date(1, 12))]
        let s = FeverFreeCalculator.status(points: points, rule: rule, now: date(2, 9))
        #expect(s == .met(since: date(1, 8)))
    }
}

@Suite struct DoseTests {
    @Test func nextAllowedUsesUserInterval() {
        let points = [med("Ibuprofen", at: date(1, 8), every: 6), med("ibuprofen ", at: date(1, 14), every: 6)]
        let s = DoseScheduler.statuses(points: points, now: date(1, 15))
        #expect(s.count == 1)
        #expect(s[0].nextAllowedAt == date(1, 20))
        #expect(s[0].dosesInLast24h == 2)
        #expect(s[0].isWaiting(now: date(1, 15)))
    }

    @Test func noIntervalMeansNoTimer() {
        let s = DoseScheduler.statuses(points: [med("Syrup", at: date(1, 8))], now: date(1, 9))
        #expect(s.first?.nextAllowedAt == nil)
        #expect(s.first?.isWaiting(now: date(1, 9)) == false)
    }

    @Test func futureEntriesIgnored() {
        let s = DoseScheduler.statuses(points: [med("X", at: date(3), every: 4)], now: date(1))
        #expect(s.isEmpty)
    }
}

@Suite struct StatsTests {
    @Test func durationIsInclusiveCalendarDays() {
        #expect(StatsCalculator.durationDays(start: date(1, 23), end: date(2, 1), now: date(5), calendar: cal) == 2)
        #expect(StatsCalculator.durationDays(start: date(1, 8), end: date(1, 20), now: date(5), calendar: cal) == 1)
    }

    @Test func sickDaysUnion() {
        let days = StatsCalculator.sickDays(episodes: [(date(1), date(3)), (date(2), date(4))], now: date(10), calendar: cal)
        #expect(days.count == 4)
    }

    @Test func topSymptoms() {
        let p = ["Cough", "Cough", "Fever", "Rash", "Cough", "Rash"].map {
            LogPoint(date: date(1), kind: .symptom, symptomName: $0)
        }
        let top = StatsCalculator.topSymptoms(p, limit: 2)
        #expect(top == [SymptomCount(name: "Cough", count: 3), SymptomCount(name: "Rash", count: 2)])
    }
}

@Suite struct OutbreakTests {
    @Test func clustersAcrossPeople() {
        let a = UUID(), b = UUID(), c = UUID()
        let items = [
            OutbreakItem(episodeID: UUID(), personID: a, start: date(1), end: date(4)),
            OutbreakItem(episodeID: UUID(), personID: b, start: date(6), end: date(8)),   // within 3 days of 4th
            OutbreakItem(episodeID: UUID(), personID: c, start: date(20), end: date(22))  // separate, single person
        ]
        let clusters = OutbreakDetector.clusters(items, now: date(25), calendar: cal)
        #expect(clusters.count == 1)
        #expect(clusters[0].map(\.personID) == [a, b])
    }
}

@Suite struct PreIllnessTests {
    @Test func detectsRiseBeforeEpisode() {
        var daily: [Date: Double] = [:]
        let start = cal.startOfDay(for: date(20))
        for offset in 1...31 {
            let d = cal.date(byAdding: .day, value: -offset, to: start)!
            daily[d] = offset <= 3 ? 64 : 58
        }
        let r = PreIllnessAnalyzer.analyze(daily: daily, episodeStarts: [date(20, 15)], calendar: cal)
        #expect(r?.episodesUsed == 1)
        #expect(abs((r?.averageDelta ?? 0) - 6) < 0.001)
    }

    @Test func requiresBaseline() {
        let start = cal.startOfDay(for: date(20))
        let daily = [cal.date(byAdding: .day, value: -1, to: start)!: 70.0]
        #expect(PreIllnessAnalyzer.analyze(daily: daily, episodeStarts: [start], calendar: cal) == nil)
    }
}

@Suite struct TemperatureTests {
    @Test func roundTrip() {
        #expect(abs(TemperatureUnit.fahrenheit.toCelsius(TemperatureUnit.fahrenheit.fromCelsius(38.3)) - 38.3) < 1e-9)
        #expect(TemperatureUnit.celsius.pickerValues.first == 34.0)
        #expect(TemperatureUnit.celsius.pickerValues.last == 42.5)
    }
}

@Suite struct PrescriptionParserTests {
    @Test func tableStyleBag() {
        let rows = [
            "튼튼약국 TEL 02-123-4567",
            "환자명 홍길동 (만 34세)",
            "조제일자 2026-12-20",
            "약품명 1회투약량 1일투여횟수 총투약일수",
            "타이레놀정500mg 1 3 3",
            "해열, 진통제",
            "코대원에스시럽 20ml 3 3",
            "슈다페드정 0.5 2 5",
            "약제비 총액 12,300원 본인부담금 3,600원",
        ]
        let p = PrescriptionParser.parse(rows: rows, calendar: cal)
        #expect(p.issuedAt.map { cal.dateComponents([.year, .month, .day], from: $0) } == DateComponents(year: 2026, month: 12, day: 20))
        #expect(p.pharmacy == "튼튼약국")
        #expect(p.drugs == [
            ScannedDrug(name: "타이레놀정500mg", amountPerDose: "1", timesPerDay: 3, days: 3),
            ScannedDrug(name: "코대원에스시럽", amountPerDose: "20ml", timesPerDay: 3, days: 3),
            ScannedDrug(name: "슈다페드정", amountPerDose: "0.5", timesPerDay: 2, days: 5),
        ])
    }

    @Test func sentenceStyleBag() {
        let rows = [
            "조제일 2026년 12월 3일",
            "생년월일 1990.01.02",
            "아목시실린캡슐 250mg 1회 1캡슐 1일 3회 5일분",
            "뮤코스타정 1회 1정 1일 2회",
            "총 투약일수 7",
        ]
        let p = PrescriptionParser.parse(rows: rows, calendar: cal)
        #expect(p.issuedAt.map { cal.component(.day, from: $0) } == 3)
        #expect(p.drugs == [
            ScannedDrug(name: "아목시실린캡슐 250mg", amountPerDose: "1캡슐", timesPerDay: 3, days: 5),
            ScannedDrug(name: "뮤코스타정", amountPerDose: "1정", timesPerDay: 2, days: 7),
        ])
    }

    @Test func nothingIsGuessed() {
        let p = PrescriptionParser.parse(rows: ["안녕하세요", "감사합니다 12 3"], calendar: cal)
        #expect(p.drugs.isEmpty)
        #expect(p.issuedAt == nil)
        let draft = PrescriptionDraft(scan: ScannedPrescription(drugs: [ScannedDrug(name: "가나정")]), photo: nil, now: date(5))
        #expect(draft.drugs.first?.timesPerDay == 0)
        #expect(draft.drugs.first?.days == 0)
    }

    @Test func rowsAreRebuiltFromCells() {
        let cells = [
            TextCell(text: "3", minX: 0.8, midY: 0.50, height: 0.02),
            TextCell(text: "타이레놀정", minX: 0.1, midY: 0.505, height: 0.02),
            TextCell(text: "조제일자 2026-12-20", minX: 0.1, midY: 0.9, height: 0.02),
            TextCell(text: "1", minX: 0.5, midY: 0.498, height: 0.02),
        ]
        #expect(TextRowGrouper.rows(cells) == ["조제일자 2026-12-20", "타이레놀정 1 3"])
    }

    @Test func coursePeriod() {
        let start = date(20, 15)
        #expect(PrescriptionSchedule.endDate(start: start, days: 3, calendar: cal) == cal.startOfDay(for: date(22)))
        #expect(PrescriptionSchedule.daysLeft(start: start, days: 3, on: date(21), calendar: cal) == 2)
        #expect(PrescriptionSchedule.daysLeft(start: start, days: 3, on: date(22, 23), calendar: cal) == 1)
        #expect(PrescriptionSchedule.daysLeft(start: start, days: 3, on: date(23), calendar: cal) == 0)
        #expect(!PrescriptionSchedule.isActive(start: start, days: 3, on: date(19), calendar: cal))
    }
}
