import Foundation
import SwiftData
import UIKit

@Model
final class Journal {
    var id: UUID = UUID()
    var name: String = ""
    var creationDate: Date = Date()
    var modifiedDate: Date = Date()
    var isTrashed: Bool = false
    var deletedDate: Date?
    var year: Int?
    var userOrder: Int?
    var author: String?
    @Relationship(deleteRule: .nullify, inverse: \WritingListSection.journals)
    var writingListSection: WritingListSection?

    @Relationship(deleteRule: .cascade, inverse: \JournalEntry.journal)
    var entries: [JournalEntry]? = []

    @Relationship(deleteRule: .cascade)
    var pageSetup: PageSetup?

    var styleSheetID: UUID?

    init(
        name: String,
        year: Int? = Calendar.current.component(.year, from: Date()),
        styleSheet: StyleSheet? = nil
    ) {
        self.name = name
        self.year = year
        self.styleSheetID = styleSheet?.id
    }

    var activeEntries: [JournalEntry] {
        (entries ?? []).filter { !$0.isTrashed }
    }

    func resolvedYear(calendar: Calendar = .current) -> Int {
        if let year {
            return year
        }

        let counts = Dictionary(grouping: activeEntries) {
            calendar.component(.year, from: $0.effectiveDate)
        }.mapValues(\.count)
        return counts.max {
            if $0.value != $1.value {
                return $0.value < $1.value
            }
            return $0.key < $1.key
        }?.key ?? calendar.component(.year, from: creationDate)
    }

    func activeEntries(inYear year: Int? = nil, calendar: Calendar = .current) -> [JournalEntry] {
        let targetYear = year ?? resolvedYear(calendar: calendar)
        return activeEntries.filter {
            calendar.component(.year, from: $0.effectiveDate) == targetYear
        }
    }

    func dateRange(calendar: Calendar = .current) -> ClosedRange<Date> {
        let year = resolvedYear(calendar: calendar)
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? creationDate
        let end = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) ?? start
        return start...end
    }

    func dateInYear(matching date: Date, calendar: Calendar = .current) -> Date {
        let year = resolvedYear(calendar: calendar)
        let source = calendar.dateComponents([.month, .day], from: date)
        var components = DateComponents(year: year, month: source.month, day: source.day)
        if let result = calendar.date(from: components),
           calendar.component(.month, from: result) == source.month {
            return result
        }
        components.day = 1
        guard let monthStart = calendar.date(from: components),
              let dayRange = calendar.range(of: .day, in: .month, for: monthStart),
              let month = source.month else {
            return dateRange(calendar: calendar).lowerBound
        }
        return calendar.date(
            from: DateComponents(year: year, month: month, day: dayRange.count)
        ) ?? monthStart
    }
}

@Model
final class JournalEntry {
    var id: UUID = UUID()
    var entryDate: Date?
    var createdDate: Date = Date()
    var modifiedDate: Date = Date()
    var content: String = ""
    var importSourceIdentifier: String?
    var isTrashed: Bool = false
    var deletedDate: Date?

    @Attribute(.externalStorage) var formattedContent: Data?
    var formattedContentSyncData: Data?
    var formattedContentSourceTextHash: String?
    var formattedContentSourceTextLength: Int?
    @Attribute(.externalStorage) var undoStackData: Data?
    @Attribute(.externalStorage) var redoStackData: Data?

    var journal: Journal?

    @Transient private var cachedAttributedContent: NSAttributedString?
    @Transient private var cachedFormattedContent: Data?
    @Transient private var cachedPlainTextHash: String?

    init(
        entryDate: Date = Date(),
        createdDate: Date = Date(),
        content: String = "",
        journal: Journal? = nil,
        importSourceIdentifier: String? = nil
    ) {
        self.entryDate = entryDate
        self.createdDate = createdDate
        self.modifiedDate = createdDate
        self.content = content
        self.journal = journal
        self.importSourceIdentifier = importSourceIdentifier
    }

    var effectiveDate: Date {
        entryDate ?? createdDate
    }

    var displayDate: Date {
        guard let entryDate else { return createdDate }
        let calendar = Calendar.current
        let entryTime = calendar.dateComponents([.hour, .minute, .second], from: entryDate)
        guard entryTime.hour == 0, entryTime.minute == 0, entryTime.second == 0 else {
            return entryDate
        }

        let day = calendar.dateComponents([.year, .month, .day], from: entryDate)
        let createdTime = calendar.dateComponents([.hour, .minute, .second], from: createdDate)
        return calendar.date(
            from: DateComponents(
                year: day.year,
                month: day.month,
                day: day.day,
                hour: createdTime.hour,
                minute: createdTime.minute,
                second: createdTime.second
            )
        ) ?? entryDate
    }

    var effectiveFormattedContent: Data? {
        formattedContentSyncData ?? formattedContent
    }

    var attributedContent: NSAttributedString {
        get {
            let data = effectiveFormattedContent
            let plainTextHash = AttributedStringSerializer.sourceTextHash(for: content)
            if let cachedAttributedContent,
               cachedFormattedContent == data,
               cachedPlainTextHash == plainTextHash {
                return cachedAttributedContent
            }

            let decoded: NSAttributedString
            if let data, !data.isEmpty {
                if AttributedStringSerializer.isLegacyRTFFormat(data),
                   let legacy = AttributedStringSerializer.fromLegacyRTF(data) {
                    decoded = legacy
                } else {
                    decoded = AttributedStringSerializer.decode(data, text: content)
                }
            } else {
                decoded = NSAttributedString(
                    string: content,
                    attributes: [
                        .font: UIFont.preferredFont(forTextStyle: .body),
                        .textStyle: UIFont.TextStyle.body.attributeValue
                    ]
                )
            }

            cachedAttributedContent = decoded
            cachedFormattedContent = data
            cachedPlainTextHash = plainTextHash
            return decoded
        }
        set {
            let data = AttributedStringSerializer.encode(newValue)
            formattedContent = data
            formattedContentSyncData = data
            content = newValue.string
            formattedContentSourceTextHash = AttributedStringSerializer.sourceTextHash(for: content)
            formattedContentSourceTextLength = AttributedStringSerializer.sourceTextLength(for: content)
            modifiedDate = Date()
            cachedAttributedContent = newValue
            cachedFormattedContent = data
            cachedPlainTextHash = formattedContentSourceTextHash
        }
    }
}

extension JournalEntry {
    func displayName(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: effectiveDate)
    }
}
