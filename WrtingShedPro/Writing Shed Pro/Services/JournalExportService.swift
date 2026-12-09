import Foundation
import SwiftData
import UIKit

enum JournalExportError: LocalizedError {
    case noEntries

    var errorDescription: String? {
        NSLocalizedString("journal.export.error.noEntries", comment: "No journal entries to export")
    }
}

@MainActor
enum JournalExportService {
    static func entries(
        in journal: Journal,
        from startDate: Date?,
        through endDate: Date?,
        calendar: Calendar = .current
    ) -> [JournalEntry] {
        journal.activeEntries(inYear: journal.resolvedYear(calendar: calendar), calendar: calendar)
            .filter { entry in
                let date = entry.effectiveDate
                if let startDate, date < calendar.startOfDay(for: startDate) {
                    return false
                }
                if let endDate,
                   let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
                   date >= exclusiveEnd {
                    return false
                }
                return true
            }
            .sorted {
                if calendar.isDate($0.effectiveDate, inSameDayAs: $1.effectiveDate) {
                    return $0.createdDate < $1.createdDate
                }
                return $0.effectiveDate < $1.effectiveDate
            }
    }

    static func assembledContent(
        for journal: Journal,
        from startDate: Date?,
        through endDate: Date?
    ) throws -> NSAttributedString {
        let entries = entries(in: journal, from: startDate, through: endDate)
        guard !entries.isEmpty else { throw JournalExportError.noEntries }

        let output = NSMutableAttributedString()
        var previousDay: Date?
        for entry in entries {
            if output.length > 0, journal.pageSetup?.hasPageBreakBetweenFiles == true {
                output.append(NSAttributedString(string: "\u{000C}"))
            }
            let isNewDay = previousDay.map {
                !Calendar.current.isDate($0, inSameDayAs: entry.effectiveDate)
            } ?? true
            if isNewDay {
                if output.length > 0, journal.pageSetup?.hasPageBreakBetweenFiles != true {
                    output.append(NSAttributedString(string: "\n"))
                }
                output.append(
                    NSAttributedString(
                        string: "\(entry.effectiveDate.formatted(date: .complete, time: .omitted))\n",
                        attributes: [
                            .font: UIFont.preferredFont(forTextStyle: .title2),
                            .textStyle: UIFont.TextStyle.title2.attributeValue
                        ]
                    )
                )
            } else {
                if journal.pageSetup?.hasPageBreakBetweenFiles != true {
                    output.append(
                        NSAttributedString(
                            string: "\n\u{2014}\n",
                            attributes: [.font: UIFont.preferredFont(forTextStyle: .body)]
                        )
                    )
                }
            }
            output.append(entry.attributedContent)
            output.append(NSAttributedString(string: "\n"))
            previousDay = entry.effectiveDate
        }
        return output
    }

    static func docxData(
        for journal: Journal,
        from startDate: Date?,
        through endDate: Date?,
        modelContext: ModelContext
    ) throws -> Data {
        let content = try assembledContent(for: journal, from: startDate, through: endDate)
        return try DOCXExportService(modelContext: modelContext)
            .exportToDOCX(content, filename: journal.name)
    }
}
