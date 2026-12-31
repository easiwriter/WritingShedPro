import XCTest
import UIKit
import SwiftData
@testable import Writing_Shed_Pro

@MainActor
final class JournalTests: XCTestCase {
    func testCreatingAndImportingJournalsRequiresPurchaseBeforeChanges() throws {
        let container = try TestModelContainerFactory.make()
        let context = ModelContext(container)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        XCTAssertThrowsError(try JournalService.createJournal(
            name: "Journal", year: 2026, styleSheet: nil, allJournals: [],
            modelContext: context, canCreateJournal: { false }
        )) { error in
            guard case JournalServiceError.journalLimit = error else {
                return XCTFail("Expected Journal Studio purchase requirement, got \(error)")
            }
        }
        XCTAssertThrowsError(try JournalBackupService.restore(
            from: url, existingJournals: [], modelContext: context, canCreateJournal: { false }
        )) { error in
            guard case JournalBackupError.journalLimit = error else {
                return XCTFail("Expected Journal Studio purchase requirement, got \(error)")
            }
        }
        XCTAssertThrowsError(try DayOneImportService.importJournal(
            from: url, existingJournals: [], modelContext: context, canCreateJournal: { false }
        )) { error in
            guard case DayOneImportError.journalLimit = error else {
                return XCTFail("Expected Journal Studio purchase requirement, got \(error)")
            }
        }
        XCTAssertTrue(try context.fetch(FetchDescriptor<Journal>()).isEmpty)
    }

    func testJournalStudioAllowsCreationAndBothImportFormats() throws {
        let container = try TestModelContainerFactory.make()
        let context = ModelContext(container)
        let previousCoalescer = WriteCoalescer.shared
        WriteCoalescer.shared = WriteCoalescer(modelContext: context)
        defer { WriteCoalescer.shared = previousCoalescer }

        let journal = try JournalService.createJournal(
            name: "Original", year: 2026, styleSheet: nil, allJournals: [],
            modelContext: context, canCreateJournal: { true }
        )
        let backupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
        let dayOneURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
        defer {
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.removeItem(at: dayOneURL)
        }
        try JournalBackupService.export(journal).write(to: backupURL)
        let restored = try JournalBackupService.restore(
            from: backupURL, existingJournals: [journal],
            modelContext: context, canCreateJournal: { true }
        )
        XCTAssertEqual(restored.name, "Original 2")

        let dayOneData = try JSONSerialization.data(withJSONObject: [
            "name": "Imported",
            "entries": [["creationDate": "2026-06-01T12:00:00Z", "text": "Entry"]]
        ])
        try dayOneData.write(to: dayOneURL)
        let summary = try DayOneImportService.importJournal(
            from: dayOneURL, existingJournals: [journal, restored],
            modelContext: context, canCreateJournal: { true }
        )
        XCTAssertEqual(summary.importedEntries, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Journal>()).count, 3)
    }

    func testJournalEntriesSortByDayThenCreationTime() {
        let calendar = Calendar(identifier: .gregorian)
        let firstDay = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let secondDay = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2))!
        let journal = Journal(name: "Test")

        let secondEntry = JournalEntry(
            entryDate: secondDay,
            createdDate: secondDay.addingTimeInterval(60),
            journal: journal
        )
        let laterFirstDayEntry = JournalEntry(
            entryDate: firstDay,
            createdDate: firstDay.addingTimeInterval(120),
            journal: journal
        )
        let earlierFirstDayEntry = JournalEntry(
            entryDate: firstDay,
            createdDate: firstDay.addingTimeInterval(60),
            journal: journal
        )
        journal.entries = [secondEntry, laterFirstDayEntry, earlierFirstDayEntry]

        let entries = JournalExportService.entries(
            in: journal,
            from: nil,
            through: nil,
            calendar: calendar
        )

        XCTAssertEqual(entries.map(\.id), [
            earlierFirstDayEntry.id,
            laterFirstDayEntry.id,
            secondEntry.id
        ])
    }

    func testJournalExportDateRangeIsInclusive() {
        let calendar = Calendar(identifier: .gregorian)
        let firstDay = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let secondDay = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2))!
        let journal = Journal(name: "Test")
        journal.entries = [
            JournalEntry(entryDate: firstDay, journal: journal),
            JournalEntry(entryDate: secondDay, journal: journal)
        ]

        let entries = JournalExportService.entries(
            in: journal,
            from: secondDay,
            through: secondDay,
            calendar: calendar
        )

        XCTAssertEqual(entries.count, 1)
        XCTAssertTrue(calendar.isDate(entries[0].effectiveDate, inSameDayAs: secondDay))
    }

    func testAttributedContentUpdatesSearchablePlainText() {
        let entry = JournalEntry()
        entry.attributedContent = NSAttributedString(string: "Journal text")

        XCTAssertEqual(entry.content, "Journal text")
        XCTAssertNotNil(entry.formattedContentSyncData)
        XCTAssertNotNil(entry.formattedContentSourceTextHash)
    }

    func testLegacyMidnightEntryDisplaysCreationTimeOnEntryDay() {
        let calendar = Calendar.current
        let entryDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4))!
        let createdDate = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 4, hour: 11, minute: 37)
        )!
        let entry = JournalEntry(entryDate: entryDate, createdDate: createdDate)

        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: entry.displayDate),
            DateComponents(year: 2026, month: 12, day: 4, hour: 11, minute: 37)
        )
    }

    func testEntryDisplayDatePreservesExplicitTime() {
        let calendar = Calendar.current
        let entryDate = calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 4, hour: 8, minute: 45)
        )!
        let entry = JournalEntry(entryDate: entryDate)

        XCTAssertEqual(entry.displayDate, entryDate)
    }

    func testDayOneImportNameRemovesExportDatePrefix() {
        let name = DayOneImportService.importedJournalName(
            from: URL(fileURLWithPath: "/tmp/2026-12-4-Journal 2026.zip"),
            sourceName: ""
        )

        XCTAssertEqual(name, "Journal 2026")
    }

    func testDayOneImportPrefersSourceJournalName() {
        let name = DayOneImportService.importedJournalName(
            from: URL(fileURLWithPath: "/tmp/2026-12-4-Export.zip"),
            sourceName: "Personal Journal"
        )

        XCTAssertEqual(name, "Personal Journal")
    }

    func testDayOnePhotoReferencePrefersMD5ArchiveName() {
        let name = DayOneImportService.preferredPhotoName(
            from: [
                "filename": "IMG_3253.jpg",
                "identifier": "F2ED72DD27BB4097939550A116E0B351",
                "md5": "9cf6863acaace6509461c9de1e8217a9"
            ]
        )

        XCTAssertEqual(name, "9cf6863acaace6509461c9de1e8217a9")
    }

    func testDayOnePDFReferencePrefersMD5ArchiveName() {
        let name = DayOneImportService.preferredPDFName(
            from: [
                "identifier": "5EF8597BFA0A45D8A4EB972049D9BA68",
                "md5": "1a9c1e0d5e9fa6b0006ab2d8ec34d6a9",
                "pdfName": "Journal 2010"
            ]
        )

        XCTAssertEqual(name, "1a9c1e0d5e9fa6b0006ab2d8ec34d6a9")
    }

    func testDayOnePDFTextSplitsDatedEntriesAndRemovesPageFooters() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let text = """
        Journal 2010
        7 June 2010 - 31 December 2010
        7 Monday
        June 2010
        First entry line one.
        First entry line two.
        Page 1
        Continuation on the next page.
        Page 2
        10Thursday
        June 2010
        Second entry.
        Page 3
        """

        let entries = DayOneImportService.parsePDFText(text, calendar: calendar)

        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: entries[0].entryDate),
            DateComponents(year: 2010, month: 6, day: 7)
        )
        XCTAssertEqual(
            entries[0].text,
            "First entry line one.\nFirst entry line two.\nContinuation on the next page."
        )
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: entries[1].entryDate),
            DateComponents(year: 2010, month: 6, day: 10)
        )
        XCTAssertEqual(entries[1].text, "Second entry.")
    }

    func testDayOnePDFTextSplitsUppercaseSingleLineDateHeadings() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let text = """
        January 2012
        FRIDAY, 6 JANUARY 2012 12:00
        First entry.
        CUDDINGTON, ENGLAND, UNITED KINGDOM
        WEDNESDAY, 11 JANUARY 2012 12:00
        Second entry.
        """

        let entries = DayOneImportService.parsePDFText(text, calendar: calendar)

        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: entries[0].entryDate),
            DateComponents(year: 2012, month: 1, day: 6, hour: 12, minute: 0)
        )
        XCTAssertEqual(
            entries[0].text,
            "First entry.\nCUDDINGTON, ENGLAND, UNITED KINGDOM"
        )
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: entries[1].entryDate),
            DateComponents(year: 2012, month: 1, day: 11, hour: 12, minute: 0)
        )
        XCTAssertEqual(entries[1].text, "Second entry.")
    }

    func testJournalAssemblyAddsPageBreakBetweenEntries() throws {
        let calendar = Calendar.current
        let journal = Journal(name: "Test", year: 2026)
        let pageSetup = PageSetup()
        pageSetup.hasPageBreakBetweenFiles = true
        journal.pageSetup = pageSetup
        journal.entries = [
            JournalEntry(
                entryDate: calendar.date(
                    from: DateComponents(year: 2026, month: 1, day: 1, hour: 9)
                )!,
                content: "First",
                journal: journal
            ),
            JournalEntry(
                entryDate: calendar.date(
                    from: DateComponents(year: 2026, month: 1, day: 2, hour: 10)
                )!,
                content: "Second",
                journal: journal
            )
        ]

        let assembled = try JournalExportService.assembledContent(
            for: journal,
            from: nil,
            through: nil
        )

        XCTAssertTrue(assembled.string.contains("\u{000C}"))
    }

    func testJournalAssemblyRetainsImageAttachments() throws {
        let journal = Journal(name: "Test", year: 2026)
        let entry = JournalEntry(
            entryDate: Calendar.current.date(
                from: DateComponents(year: 2026, month: 1, day: 1, hour: 9)
            )!,
            journal: journal
        )
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: 2, height: 2)))
        }
        let attachment = try XCTUnwrap(
            image.pngData().flatMap { ImageAttachment.from(imageData: $0) }
        )
        let content = NSMutableAttributedString(string: "Before\n")
        content.append(NSAttributedString(attachment: attachment))
        content.append(NSAttributedString(string: "\nAfter"))
        entry.attributedContent = content
        journal.entries = [entry]

        let assembled = try JournalExportService.assembledContent(
            for: journal,
            from: nil,
            through: nil
        )
        var imageCount = 0
        assembled.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: assembled.length)
        ) { value, _, _ in
            if value is ImageAttachment {
                imageCount += 1
            }
        }

        XCTAssertEqual(imageCount, 1)
    }

    func testLegacyJournalResolvesYearWithMostEntries() {
        let calendar = Calendar(identifier: .gregorian)
        let journal = Journal(name: "Legacy", year: 2026)
        journal.year = nil
        journal.entries = [
            JournalEntry(
                entryDate: calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!,
                journal: journal
            ),
            JournalEntry(
                entryDate: calendar.date(from: DateComponents(year: 2025, month: 1, day: 1))!,
                journal: journal
            ),
            JournalEntry(
                entryDate: calendar.date(from: DateComponents(year: 2025, month: 2, day: 1))!,
                journal: journal
            )
        ]

        XCTAssertEqual(journal.resolvedYear(calendar: calendar), 2025)
    }

    func testJournalEntriesAreRestrictedToJournalYear() {
        let calendar = Calendar(identifier: .gregorian)
        let journal = Journal(name: "2025 Journal", year: 2025)
        journal.entries = [
            JournalEntry(
                entryDate: calendar.date(from: DateComponents(year: 2024, month: 12, day: 31))!,
                journal: journal
            ),
            JournalEntry(
                entryDate: calendar.date(from: DateComponents(year: 2025, month: 1, day: 1))!,
                journal: journal
            )
        ]

        let entries = journal.activeEntries(inYear: nil, calendar: calendar)

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(calendar.component(.year, from: entries[0].effectiveDate), 2025)
    }

    func testJournalDateMappingClampsLeapDay() {
        let calendar = Calendar(identifier: .gregorian)
        let journal = Journal(name: "2025 Journal", year: 2025)
        let leapDay = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29))!

        let mapped = journal.dateInYear(matching: leapDay, calendar: calendar)

        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: mapped),
            DateComponents(year: 2025, month: 2, day: 28)
        )
    }
}
