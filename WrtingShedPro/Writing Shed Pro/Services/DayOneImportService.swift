import Foundation
import SwiftData
import UIKit
import Compression
import PDFKit

struct DayOneImportSummary {
    let journalName: String
    let importedEntries: Int
    let skippedDuplicates: Int
    let importedPhotos: Int
    let missingPhotos: Int
    let importedPDFEntries: Int
    let failedPDFAttachments: Int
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
    struct PDFTextEntry {
        let entryDate: Date
        let text: String
    }

    private struct PDFAttachment {
        let identifier: String
        let preferredName: String
    }

    private struct ParsedEntry {
        let identifier: String?
        let entryDate: Date
        let createdDate: Date
        let modifiedDate: Date
        let text: String
        let photoNames: [String]
        let pdfAttachments: [PDFAttachment]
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

        let expanded = expandPDFAttachments(
            in: parsed.entries,
            below: source.mediaRoot
        )
        let existingIdentifiers = Set(
            existingJournals
                .flatMap(\.activeEntries)
                .compactMap(\.importSourceIdentifier)
        )
        var seenIdentifiers = existingIdentifiers
        var skippedDuplicates = 0
        var candidates: [ParsedEntry] = []
        for parsedEntry in expanded.entries.sorted(by: { $0.createdDate < $1.createdDate }) {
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
                missingPhotos: 0,
                importedPDFEntries: expanded.importedEntries,
                failedPDFAttachments: expanded.failedAttachments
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
            missingPhotos: missingPhotos,
            importedPDFEntries: expanded.importedEntries,
            failedPDFAttachments: expanded.failedAttachments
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
        let pdfAttachments = (dictionary["pdfAttachments"] as? [[String: Any]] ?? [])
            .compactMap { attachment -> PDFAttachment? in
                guard let identifier = attachment["identifier"] as? String,
                      let preferredName = preferredPDFName(from: attachment) else {
                    return nil
                }
                return PDFAttachment(identifier: identifier, preferredName: preferredName)
            }

        return ParsedEntry(
            identifier: dictionary["uuid"] as? String ?? dictionary["id"] as? String,
            entryDate: localEntryDate,
            createdDate: createdDate,
            modifiedDate: modifiedDate,
            text: dictionary["text"] as? String ?? "",
            photoNames: photos,
            pdfAttachments: pdfAttachments
        )
    }

    static func preferredPhotoName(from photo: [String: Any]) -> String? {
        // Current Day One exports name files by their MD5 rather than the original filename.
        photo["md5"] as? String
            ?? photo["identifier"] as? String
            ?? photo["filename"] as? String
    }

    static func preferredPDFName(from attachment: [String: Any]) -> String? {
        attachment["md5"] as? String
            ?? attachment["identifier"] as? String
            ?? attachment["filename"] as? String
    }

    private static func expandPDFAttachments(
        in entries: [ParsedEntry],
        below mediaRoot: URL
    ) -> (entries: [ParsedEntry], importedEntries: Int, failedAttachments: Int) {
        var result: [ParsedEntry] = []
        var importedEntries = 0
        var failedAttachments = 0

        for entry in entries {
            guard !entry.pdfAttachments.isEmpty else {
                result.append(entry)
                continue
            }

            var extractedEntries: [ParsedEntry] = []
            for attachment in entry.pdfAttachments {
                guard let pdfURL = locateMedia(named: attachment.preferredName, below: mediaRoot),
                      let document = PDFDocument(url: pdfURL) else {
                    failedAttachments += 1
                    continue
                }

                let text = (0..<document.pageCount)
                    .compactMap { document.page(at: $0)?.string }
                    .joined(separator: "\n")
                let pdfEntries = parsePDFText(text)
                guard !pdfEntries.isEmpty else {
                    failedAttachments += 1
                    continue
                }

                let sourceIdentifier = entry.identifier ?? attachment.identifier
                for (index, pdfEntry) in pdfEntries.enumerated() {
                    extractedEntries.append(
                        ParsedEntry(
                            identifier: "\(sourceIdentifier):pdf:\(attachment.identifier):\(index)",
                            entryDate: pdfEntry.entryDate,
                            createdDate: pdfEntry.entryDate,
                            modifiedDate: entry.modifiedDate,
                            text: pdfEntry.text,
                            photoNames: [],
                            pdfAttachments: []
                        )
                    )
                }
                importedEntries += pdfEntries.count
            }

            if extractedEntries.isEmpty {
                result.append(entry)
            } else {
                result.append(contentsOf: extractedEntries)
            }
        }

        return (result, importedEntries, failedAttachments)
    }

    static func parsePDFText(
        _ text: String,
        calendar: Calendar = .current
    ) -> [PDFTextEntry] {
        let weekday = "(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)"
        let month = "(January|February|March|April|May|June|July|August|September|October|November|December)"
        let pattern = #"(?im)^(?:([0-3]?\d)\s*"# + weekday + #"\s*\n"# + month
            + #"\s+(\d{4})|"# + weekday + #",\s*([0-3]?\d)\s+"# + month
            + #"\s+(\d{4})(?:\s+(\d{1,2}):(\d{2}))?)\s*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return []
        }

        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter {
                String($0).trimmingCharacters(in: .whitespaces)
                    .range(of: #"^Page \d+$"#, options: .regularExpression) == nil
            }
            .joined(separator: "\n")
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        let matches = expression.matches(in: normalized, range: range)

        return matches.enumerated().compactMap { index, match in
            let captureOffset = match.range(at: 1).location == NSNotFound ? 3 : 0
            let hour = integerCapture(at: 7, in: match, text: normalized) ?? 0
            let minute = integerCapture(at: 8, in: match, text: normalized) ?? 0
            guard let dayRange = Range(match.range(at: 1 + captureOffset), in: normalized),
                  let monthRange = Range(match.range(at: 2 + captureOffset), in: normalized),
                  let yearRange = Range(match.range(at: 3 + captureOffset), in: normalized),
                  let day = Int(normalized[dayRange]),
                  let monthNumber = monthNumber(for: String(normalized[monthRange])),
                  let year = Int(normalized[yearRange]),
                  let entryDate = calendar.date(
                    from: DateComponents(
                        year: year,
                        month: monthNumber,
                        day: day,
                        hour: hour,
                        minute: minute
                    )
                  ),
                  let contentStart = Range(match.range, in: normalized)?.upperBound else {
                return nil
            }

            let contentEnd: String.Index
            if index + 1 < matches.count,
               let nextRange = Range(matches[index + 1].range, in: normalized) {
                contentEnd = nextRange.lowerBound
            } else {
                contentEnd = normalized.endIndex
            }
            let content = String(normalized[contentStart..<contentEnd])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            return PDFTextEntry(entryDate: entryDate, text: content)
        }
    }

    private static func integerCapture(
        at index: Int,
        in match: NSTextCheckingResult,
        text: String
    ) -> Int? {
        guard match.numberOfRanges > index,
              match.range(at: index).location != NSNotFound,
              let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        return Int(text[range])
    }

    private static func monthNumber(for month: String) -> Int? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.monthSymbols.firstIndex {
            $0.caseInsensitiveCompare(month) == .orderedSame
        }.map { $0 + 1 }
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
        locateMedia(named: name, below: root)
    }

    private static func locateMedia(named name: String, below root: URL) -> URL? {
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
