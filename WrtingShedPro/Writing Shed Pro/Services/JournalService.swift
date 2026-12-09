import Foundation
import SwiftData

enum JournalServiceError: LocalizedError {
    case emptyName
    case invalidYear
    case duplicateName
    case journalLimit
    case mutationBlocked
    case entryOutsideJournalYear
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return NSLocalizedString("journal.error.emptyName", comment: "Journal name is required")
        case .invalidYear:
            return NSLocalizedString("journal.error.invalidYear", comment: "Journal year is invalid")
        case .duplicateName:
            return NSLocalizedString("journal.error.duplicateName", comment: "Journal name already exists")
        case .journalLimit:
            return NSLocalizedString("journal.error.limit", comment: "Journal limit reached")
        case .mutationBlocked:
            return NSLocalizedString("journal.error.readOnly", comment: "Journal editing requires Full Access")
        case .entryOutsideJournalYear:
            return NSLocalizedString("journal.error.entryYear", comment: "Entry date outside Journal year")
        case .saveFailed(let error):
            return String(
                format: NSLocalizedString("journal.error.saveFailed", comment: "Journal save failed"),
                error.localizedDescription
            )
        }
    }
}

@MainActor
enum JournalService {
    static func createJournal(
        name: String,
        year: Int,
        styleSheet: StyleSheet?,
        allJournals: [Journal],
        modelContext: ModelContext
    ) throws -> Journal {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw JournalServiceError.emptyName }
        guard (1...9999).contains(year) else { throw JournalServiceError.invalidYear }
        guard !allJournals.contains(where: {
            !$0.isTrashed && $0.name.compare(trimmedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else {
            throw JournalServiceError.duplicateName
        }

        let activeCount = allJournals.filter { !$0.isTrashed }.count
        guard EntitlementManager.shared.canCreateJournal(existingCount: activeCount) else {
            throw JournalServiceError.journalLimit
        }

        let journal = Journal(
            name: trimmedName,
            year: year,
            styleSheet: styleSheet ?? StyleSheetService.getDefaultStyleSheet(context: modelContext)
        )
        journal.userOrder = ProjectSortService.nextWritingUserOrder(in: modelContext)
        modelContext.insert(journal)

        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "create-journal")
            return journal
        } catch {
            modelContext.delete(journal)
            throw JournalServiceError.saveFailed(error)
        }
    }

    static func createEntry(
        in journal: Journal,
        on date: Date,
        modelContext: ModelContext
    ) throws -> JournalEntry {
        guard EntitlementManager.shared.canModifyJournal() else {
            throw JournalServiceError.mutationBlocked
        }
        guard Calendar.current.component(.year, from: date) == journal.resolvedYear() else {
            throw JournalServiceError.entryOutsideJournalYear
        }

        let calendar = Calendar.current
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let currentTime = calendar.dateComponents([.hour, .minute, .second], from: Date())
        let entryDate = calendar.date(
            from: DateComponents(
                year: day.year,
                month: day.month,
                day: day.day,
                hour: currentTime.hour,
                minute: currentTime.minute,
                second: currentTime.second
            )
        ) ?? date
        let entry = JournalEntry(entryDate: entryDate, journal: journal)
        modelContext.insert(entry)
        if journal.entries == nil {
            journal.entries = []
        }
        journal.entries?.append(entry)
        journal.modifiedDate = Date()

        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "create-journal-entry")
            return entry
        } catch {
            modelContext.delete(entry)
            throw JournalServiceError.saveFailed(error)
        }
    }
}
