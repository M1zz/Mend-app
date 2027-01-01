import Foundation
import SwiftData
import Testing
@testable import Mend

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return c
}()

private func date(_ day: Int, _ hour: Int = 9) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
}

@MainActor
private func makeContext() throws -> (ModelContext, Person) {
    let schema = Schema(versionedSchema: SchemaV1.self)
    let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    let context = ModelContext(container)
    let person = Person(name: "Mina", emoji: "👧")
    context.insert(person)
    return (context, person)
}

private func draft(day: Int, days: Int) -> PrescriptionDraft {
    var d = PrescriptionDraft()
    d.issuedAt = date(day)
    d.drugs = [DrugDraft(name: "타이레놀정", amountPerDose: "1정", timesPerDay: 3, days: days), DrugDraft(name: "  ")]
    return d
}

@MainActor
@Suite(.serialized) struct LogServiceTests {
    @Test func firstLogCreatesEpisode() throws {
        let (context, person) = try makeContext()
        #expect(person.activeEpisode == nil)
        LogService.logTemperature(38.44, for: person, at: date(10), context: context)
        #expect(person.episodes?.count == 1)
        #expect(person.activeEpisode?.startedAt == date(10))
        #expect(person.activeEpisode?.latestTemperature?.temperatureC == 38.4)
    }

    @Test func backdatedEntryExtendsStart() throws {
        let (context, person) = try makeContext()
        LogService.logNote("a", for: person, at: date(10), context: context)
        LogService.logSymptom("Cough", severity: 9, for: person, at: date(8), context: context)
        #expect(person.episodes?.count == 1)
        #expect(person.activeEpisode?.startedAt == date(8))
        #expect(person.activeEpisode?.entries?.first { $0.kind == .symptom }?.severity == 3)
    }

    @Test func onlyOneActiveEpisodePerPerson() throws {
        let (context, person) = try makeContext()
        LogService.logNote("first", for: person, at: date(1), context: context)
        let first = try #require(person.activeEpisode)
        LogService.endEpisode(first, at: date(3), context: context)
        LogService.logNote("second", for: person, at: date(10), context: context)
        #expect(person.episodes?.count == 2)
        LogService.reopenEpisode(first, context: context)
        #expect((person.episodes ?? []).filter(\.isActive).count == 1)
        #expect(person.activeEpisode?.id == first.id)
    }

    @Test func runningCourseJoinsActiveEpisode() throws {
        let (context, person) = try makeContext()
        let p = LogService.savePrescription(draft(day: 20, days: 5), for: person, now: date(21), calendar: cal, context: context)
        #expect(p.sortedDrugs.map(\.name) == ["타이레놀정"])
        #expect(p.episode?.isActive == true)
        #expect(p.episode?.startedAt == date(20))
        #expect(person.currentDrugs(on: date(22)).count == 1)
    }

    @Test func oldBagBecomesPastEpisode() throws {
        let (context, person) = try makeContext()
        let p = LogService.savePrescription(draft(day: 1, days: 3), for: person, now: date(21), calendar: cal, context: context)
        let episode = try #require(p.episode)
        #expect(!episode.isActive)
        #expect(person.activeEpisode == nil)
        #expect(StatsCalculator.durationDays(start: episode.startedAt, end: episode.endedAt, now: date(21), calendar: cal) == 3)
    }

    @Test func bagFilesUnderCoveringEpisode() throws {
        let (context, person) = try makeContext()
        LogService.logNote("sick", for: person, at: date(1), context: context)
        let episode = try #require(person.activeEpisode)
        LogService.endEpisode(episode, at: date(6), context: context)
        let p = LogService.savePrescription(draft(day: 2, days: 3), for: person, now: date(21), calendar: cal, context: context)
        #expect(p.episode?.id == episode.id)
        #expect(person.episodes?.count == 1)
    }

    @Test func deletingEpisodeKeepsPrescription() throws {
        let (context, person) = try makeContext()
        let p = LogService.savePrescription(draft(day: 1, days: 3), for: person, now: date(21), calendar: cal, context: context)
        LogService.delete(try #require(p.episode), context: context)
        #expect(person.prescriptions?.count == 1)
        #expect(person.prescriptions?.first?.episode == nil)
    }

    @Test func backupRoundTripKeepsPrescriptions() throws {
        let (context, person) = try makeContext()
        let p = LogService.savePrescription(draft(day: 1, days: 3), for: person, now: date(21), calendar: cal, context: context)
        let data = try BackupService.makeBackup(context: context)

        let (other, _) = try makeContext()
        try BackupService.restore(from: data, context: other)
        try BackupService.restore(from: data, context: other) // a second import must not duplicate
        let restored = try other.fetch(FetchDescriptor<Prescription>())
        #expect(restored.count == 1)
        #expect(restored.first?.id == p.id)
        #expect(restored.first?.person?.id == person.id)
        #expect(restored.first?.episode?.id == p.episode?.id)
        #expect(restored.first?.sortedDrugs.map(\.amountPerDose) == ["1정"])
    }

    @Test func oldBackupWithoutPrescriptionsStillImports() throws {
        let (context, person) = try makeContext()
        LogService.logNote("a", for: person, at: date(1), context: context)
        var json = try #require(try JSONSerialization.jsonObject(with: BackupService.makeBackup(context: context)) as? [String: Any])
        var people = try #require(json["people"] as? [[String: Any]])
        people[0]["prescriptions"] = nil
        json["people"] = people
        let (other, _) = try makeContext()
        #expect(try BackupService.restore(from: JSONSerialization.data(withJSONObject: json), context: other) == 1)
    }
}
