import Foundation
import SwiftData

private struct JournalBackupEnvelope: Codable {
    let formatVersion: Int
    let kind: String
    let journal: JournalBackupData
}

private struct JournalBackupData: Codable {
    let name: String
    let author: String?
    let year: Int?
    let creationDate: Date
    let modifiedDate: Date
    let entries: [JournalEntryBackupData]
}

private struct JournalEntryBackupData: Codable {
    let entryDate: Date?
    let createdDate: Date
    let modifiedDate: Date
    let content: String
    let formattedContent: Data?
    let formattedContentSourceTextHash: String?
    let formattedContentSourceTextLength: Int?
    let importSourceIdentifier: String?
}

enum JournalBackupError: LocalizedError {
    case invalidData
    case journalLimit
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return NSLocalizedString("journal.backup.error.invalid", comment: "Invalid Journal backup")
        case .journalLimit:
            return NSLocalizedString("journal.error.limit", comment: "Journal limit reached")
        case .saveFailed(let error):
            return String(
                format: NSLocalizedString("journal.backup.error.saveFailed", comment: "Journal backup restore failed"),
                error.localizedDescription
            )
        }
    }
}

@MainActor
enum JournalBackupService {
    static func recognizesBackup(_ data: Data) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(JournalBackupEnvelope.self, from: data) else {
            return false
        }
        return envelope.kind == "journal" && envelope.formatVersion == 1
    }

    static func export(_ journal: Journal) throws -> Data {
        let data = JournalBackupData(
            name: journal.name,
            author: journal.author,
            year: journal.resolvedYear(),
            creationDate: journal.creationDate,
            modifiedDate: journal.modifiedDate,
            entries: journal.activeEntries.map {
                JournalEntryBackupData(
                    entryDate: $0.entryDate,
                    createdDate: $0.createdDate,
                    modifiedDate: $0.modifiedDate,
                    content: $0.content,
                    formattedContent: $0.effectiveFormattedContent,
                    formattedContentSourceTextHash: $0.formattedContentSourceTextHash,
                    formattedContentSourceTextLength: $0.formattedContentSourceTextLength,
                    importSourceIdentifier: $0.importSourceIdentifier
                )
            }
        )
        let envelope = JournalBackupEnvelope(formatVersion: 1, kind: "journal", journal: data)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    static func restore(
        from url: URL,
        existingJournals: [Journal],
        modelContext: ModelContext
    ) throws -> Journal {
        guard EntitlementManager.shared.canCreateJournal(
            existingCount: existingJournals.filter { !$0.isTrashed }.count
        ) else {
            throw JournalBackupError.journalLimit
        }

        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(JournalBackupEnvelope.self, from: Data(contentsOf: url)),
              envelope.kind == "journal",
              envelope.formatVersion == 1 else {
            throw JournalBackupError.invalidData
        }

        let name = uniqueName(envelope.journal.name, existingJournals: existingJournals)
        let journal = Journal(
            name: name,
            year: envelope.journal.year,
            styleSheet: StyleSheetService.getDefaultStyleSheet(context: modelContext)
        )
        journal.userOrder = ProjectSortService.nextWritingUserOrder(in: modelContext)
        journal.author = envelope.journal.author
        journal.creationDate = envelope.journal.creationDate
        journal.modifiedDate = envelope.journal.modifiedDate

        for source in envelope.journal.entries {
            let entry = JournalEntry(
                entryDate: source.entryDate ?? source.createdDate,
                createdDate: source.createdDate,
                content: source.content,
                journal: journal,
                importSourceIdentifier: source.importSourceIdentifier
            )
            entry.modifiedDate = source.modifiedDate
            entry.formattedContent = source.formattedContent
            entry.formattedContentSyncData = source.formattedContent
            entry.formattedContentSourceTextHash = source.formattedContentSourceTextHash
            entry.formattedContentSourceTextLength = source.formattedContentSourceTextLength
            journal.entries?.append(entry)
        }
        if envelope.journal.year == nil {
            journal.year = journal.resolvedYear()
        }

        modelContext.insert(journal)
        for entry in journal.entries ?? [] {
            modelContext.insert(entry)
        }
        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "json-import-journal-backup-final")
            return journal
        } catch {
            modelContext.delete(journal)
            throw JournalBackupError.saveFailed(error)
        }
    }

    private static func uniqueName(_ requested: String, existingJournals: [Journal]) -> String {
        let names = Set(existingJournals.map { $0.name.lowercased() })
        guard names.contains(requested.lowercased()) else { return requested }
        var suffix = 2
        while names.contains("\(requested) \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(requested) \(suffix)"
    }
}
