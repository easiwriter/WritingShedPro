import Foundation
import SwiftData
import UIKit
import Compression

struct DayOneImportSummary {
    let journalName: String
    let importedEntries: Int
    let skippedDuplicates: Int
    let importedPhotos: Int
    let missingPhotos: Int
}

enum DayOneImportError: LocalizedError {
    case unsupportedArchive
    case missingJSON
    case invalidJSON
    case noEntries
    case journalLimit
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .unsupportedArchive:
            return NSLocalizedString("journal.import.error.archive", comment: "Day One archive must be expanded")
        case .missingJSON:
            return NSLocalizedString("journal.import.error.missingJSON", comment: "Day One JSON file missing")
        case .invalidJSON:
            return NSLocalizedString("journal.import.error.invalidJSON", comment: "Invalid Day One JSON")
        case .noEntries:
            return NSLocalizedString("journal.import.error.noEntries", comment: "No Day One entries found")
        case .journalLimit:
            return NSLocalizedString("journal.error.limit", comment: "Journal limit reached")
        case .saveFailed(let error):
            return String(
                format: NSLocalizedString("journal.import.error.saveFailed", comment: "Day One import save failed"),
                error.localizedDescription
            )
        }
    }
}

@MainActor
enum DayOneImportService {
    private struct ParsedEntry {
        let identifier: String?
        let entryDate: Date
        let createdDate: Date
        let modifiedDate: Date
        let text: String
        let photoNames: [String]
    }

    static func recognizesJSON(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data),
              let parsed = try? parse(root: root) else {
            return false
        }
        return !parsed.entries.isEmpty
    }

    static func importJournal(
        from selectedURL: URL,
        existingJournals: [Journal],
        modelContext: ModelContext
    ) throws -> DayOneImportSummary {
        let accessed = selectedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                selectedURL.stopAccessingSecurityScopedResource()
            }
        }

        let extractedDirectory: URL?
        if selectedURL.pathExtension.lowercased() == "zip" {
            extractedDirectory = try DayOneZIPExtractor.extractArchive(at: selectedURL)
        } else {
            extractedDirectory = nil
        }
        defer {
            if let extractedDirectory {
                try? FileManager.default.removeItem(at: extractedDirectory)
            }
        }

        let source = try locateJSONSource(from: extractedDirectory ?? selectedURL)
        let data = try Data(contentsOf: source.jsonURL)
        let root = try JSONSerialization.jsonObject(with: data)
        let parsed = try parse(root: root)
        guard !parsed.entries.isEmpty else { throw DayOneImportError.noEntries }

        let existingIdentifiers = Set(
            existingJournals
                .flatMap(\.activeEntries)
                .compactMap(\.importSourceIdentifier)
        )
        var seenIdentifiers = existingIdentifiers
        var skippedDuplicates = 0
        var candidates: [ParsedEntry] = []
        for parsedEntry in parsed.entries.sorted(by: { $0.createdDate < $1.createdDate }) {
            let namespacedIdentifier = parsedEntry.identifier.map { "dayone:\($0)" }
            if let namespacedIdentifier, seenIdentifiers.contains(namespacedIdentifier) {
                skippedDuplicates += 1
                continue
            }
            if let namespacedIdentifier {
                seenIdentifiers.insert(namespacedIdentifier)
            }
            candidates.append(parsedEntry)
        }

        let baseName = importedJournalName(from: selectedURL, sourceName: parsed.name)
        guard !candidates.isEmpty else {
            return DayOneImportSummary(
                journalName: baseName,
                importedEntries: 0,
                skippedDuplicates: skippedDuplicates,
                importedPhotos: 0,
                missingPhotos: 0
            )
        }

        let calendar = Calendar.current
        let entriesByYear = Dictionary(grouping: candidates) {
            calendar.component(.year, from: $0.entryDate)
        }
        let years = entriesByYear.keys.sorted()
        let existingCount = existingJournals.filter { !$0.isTrashed }.count
        for offset in years.indices {
            guard EntitlementManager.shared.canCreateJournal(existingCount: existingCount + offset) else {
                throw DayOneImportError.journalLimit
            }
        }

        var createdJournals: [Journal] = []
        var importedEntries = 0
        var importedPhotos = 0
        var missingPhotos = 0
        let defaultStyleSheet = StyleSheetService.getDefaultStyleSheet(context: modelContext)
        let firstUserOrder = ProjectSortService.nextWritingUserOrder(in: modelContext)

        for (index, year) in years.enumerated() {
            guard let yearEntries = entriesByYear[year] else { continue }
            let journalName = uniqueJournalName(
                baseName,
                year: year,
                existingJournals: existingJournals + createdJournals
            )
            let journal = Journal(name: journalName, year: year, styleSheet: defaultStyleSheet)
            journal.userOrder = firstUserOrder.map { $0 + index }

            for parsedEntry in yearEntries {
                let namespacedIdentifier = parsedEntry.identifier.map { "dayone:\($0)" }
                let entry = JournalEntry(
                    entryDate: parsedEntry.entryDate,
                    createdDate: parsedEntry.createdDate,
                    content: parsedEntry.text,
                    journal: journal,
                    importSourceIdentifier: namespacedIdentifier
                )
                entry.modifiedDate = parsedEntry.modifiedDate

                let attributed = markdownAttributedString(parsedEntry.text)
                let mutable = NSMutableAttributedString(attributedString: attributed)
                for photoName in parsedEntry.photoNames {
                    if let photoURL = locatePhoto(named: photoName, below: source.mediaRoot),
                       let photoData = try? Data(contentsOf: photoURL),
                       let attachment = ImageAttachment.from(imageData: photoData) {
                        if mutable.length > 0 && !mutable.string.hasSuffix("\n") {
                            mutable.append(NSAttributedString(string: "\n"))
                        }
                        mutable.append(NSAttributedString(attachment: attachment))
                        mutable.append(NSAttributedString(string: "\n"))
                        importedPhotos += 1
                    } else {
                        missingPhotos += 1
                    }
                }
                entry.attributedContent = mutable

                journal.entries?.append(entry)
                importedEntries += 1
            }

            modelContext.insert(journal)
            for entry in journal.entries ?? [] {
                modelContext.insert(entry)
            }
            createdJournals.append(journal)
        }

        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "json-import-day-one-final")
        } catch {
            for journal in createdJournals {
                modelContext.delete(journal)
            }
            throw DayOneImportError.saveFailed(error)
        }

        return DayOneImportSummary(
            journalName: createdJournals.map(\.name).joined(separator: ", "),
            importedEntries: importedEntries,
            skippedDuplicates: skippedDuplicates,
            importedPhotos: importedPhotos,
            missingPhotos: missingPhotos
        )
    }

    private static func locateJSONSource(from selectedURL: URL) throws -> (
        jsonURL: URL,
        mediaRoot: URL,
        defaultName: String
    ) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: selectedURL.path, isDirectory: &isDirectory) else {
            throw DayOneImportError.missingJSON
        }

        if !isDirectory.boolValue {
            guard selectedURL.pathExtension.lowercased() == "json" else {
                throw DayOneImportError.missingJSON
            }
            return (
                selectedURL,
                selectedURL.deletingLastPathComponent(),
                selectedURL.deletingPathExtension().lastPathComponent
            )
        }

        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: selectedURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            throw DayOneImportError.missingJSON
        }
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "json" {
            return (url, selectedURL, selectedURL.lastPathComponent)
        }
        throw DayOneImportError.missingJSON
    }

    private static func parse(root: Any) throws -> (name: String, entries: [ParsedEntry]) {
        let entryObjects: [[String: Any]]
        let name: String

        if let dictionary = root as? [String: Any] {
            entryObjects = dictionary["entries"] as? [[String: Any]] ?? []
            name = dictionary["name"] as? String
                ?? (dictionary["metadata"] as? [String: Any])?["name"] as? String
                ?? ""
        } else if let entries = root as? [[String: Any]] {
            entryObjects = entries
            name = ""
        } else {
            throw DayOneImportError.invalidJSON
        }

        let parsedEntries = entryObjects.compactMap(parseEntry)
        guard !entryObjects.isEmpty, parsedEntries.count == entryObjects.count else {
            throw DayOneImportError.invalidJSON
        }
        return (name, parsedEntries)
    }

    private static func parseEntry(_ dictionary: [String: Any]) -> ParsedEntry? {
        guard let createdDate = date(
            from: dictionary["creationDate"] ?? dictionary["createdDate"] ?? dictionary["date"]
        ) else {
            return nil
        }

        let modifiedDate = date(from: dictionary["modifiedDate"]) ?? createdDate
        let timeZone = (dictionary["timeZone"] as? String).flatMap(TimeZone.init(identifier:))
        var sourceCalendar = Calendar(identifier: .gregorian)
        sourceCalendar.timeZone = timeZone ?? .current
        let localComponents = sourceCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: createdDate
        )
        let localEntryDate = Calendar.current.date(from: localComponents) ?? createdDate

        let photos = (dictionary["photos"] as? [[String: Any]] ?? [])
            .compactMap(preferredPhotoName)

        return ParsedEntry(
            identifier: dictionary["uuid"] as? String ?? dictionary["id"] as? String,
            entryDate: localEntryDate,
            createdDate: createdDate,
            modifiedDate: modifiedDate,
            text: dictionary["text"] as? String ?? "",
            photoNames: photos
        )
    }

    static func preferredPhotoName(from photo: [String: Any]) -> String? {
        // Current Day One exports name files by their MD5 rather than the original filename.
        photo["md5"] as? String
            ?? photo["identifier"] as? String
            ?? photo["filename"] as? String
    }

    private static func date(from value: Any?) -> Date? {
        if let interval = value as? TimeInterval {
            return Date(timeIntervalSince1970: interval)
        }
        guard let string = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }

    private static func markdownAttributedString(_ text: String) -> NSAttributedString {
        guard let markdown = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .full)
        ) else {
            return NSAttributedString(
                string: text,
                attributes: [.font: UIFont.preferredFont(forTextStyle: .body)]
            )
        }
        return NSAttributedString(markdown)
    }

    private static func locatePhoto(named name: String, below root: URL) -> URL? {
        let direct = root.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let requestedStem = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        for case let url as URL in enumerator {
            if url.lastPathComponent == name
                || url.deletingPathExtension().lastPathComponent == requestedStem {
                return url
            }
        }
        return nil
    }

    static func importedJournalName(from selectedURL: URL, sourceName: String) -> String {
        let trimmedSourceName = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = selectedURL.hasDirectoryPath
            ? selectedURL.lastPathComponent
            : selectedURL.deletingPathExtension().lastPathComponent
        let requestedName = trimmedSourceName.isEmpty ? fallbackName : trimmedSourceName
        let withoutExportDate = requestedName.replacingOccurrences(
            of: #"^\d{4}-\d{1,2}-\d{1,2}[-_\s]+"#,
            with: "",
            options: .regularExpression
        )
        let normalizedName = withoutExportDate.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedName.isEmpty
            ? NSLocalizedString("journal.import.defaultName", comment: "Imported journal default name")
            : normalizedName
    }

    private static func uniqueJournalName(
        _ requested: String,
        year: Int,
        existingJournals: [Journal]
    ) -> String {
        let base = requested.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? NSLocalizedString("journal.import.defaultName", comment: "Imported journal default name")
            : requested.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Set(
            existingJournals
                .filter { $0.resolvedYear() == year }
                .map { $0.name.lowercased() }
        )
        guard names.contains(base.lowercased()) else { return base }

        var suffix = 2
        while names.contains("\(base) \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }
}
