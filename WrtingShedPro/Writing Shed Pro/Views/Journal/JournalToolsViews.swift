import SwiftUI
import UIKit

struct JournalSearchView: View {
    private struct Match: Identifiable {
        let entry: JournalEntry
        let count: Int

        var id: UUID { entry.id }
    }

    @Bindable var journal: Journal
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var replacementText = ""
    @State private var isCaseSensitive = false
    @State private var showReplaceConfirmation = false
    @State private var replacementCount = 0
    @State private var showReplacementResult = false
    @State private var upgradePromptReason: UpgradePromptReason?

    private var matches: [Match] {
        guard !searchText.isEmpty else { return [] }
        return journal.activeEntries(inYear: journal.resolvedYear())
            .compactMap { entry in
                let count = occurrenceCount(in: entry.content)
                return count > 0 ? Match(entry: entry, count: count) : nil
            }
            .sorted { $0.entry.effectiveDate > $1.entry.effectiveDate }
    }

    private var totalMatchCount: Int {
        matches.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        NSLocalizedString("journal.search.find", comment: "Journal search text"),
                        text: $searchText
                    )
                    TextField(
                        NSLocalizedString("journal.search.replaceWith", comment: "Journal replacement text"),
                        text: $replacementText
                    )
                    Toggle(
                        NSLocalizedString("journal.search.caseSensitive", comment: "Case-sensitive Journal search"),
                        isOn: $isCaseSensitive
                    )
                    Button {
                        guard EntitlementManager.shared.canModifyJournal() else {
                            upgradePromptReason = .journalLimit
                            return
                        }
                        showReplaceConfirmation = true
                    } label: {
                        Label(
                            NSLocalizedString("journal.search.replaceAll", comment: "Replace all Journal matches"),
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                    .disabled(totalMatchCount == 0)
                }

                Section(
                    String(
                        format: NSLocalizedString("journal.search.results", comment: "Journal search result count"),
                        totalMatchCount
                    )
                ) {
                    if matches.isEmpty {
                        Text(
                            searchText.isEmpty
                                ? NSLocalizedString("journal.search.prompt", comment: "Journal search prompt")
                                : NSLocalizedString("journal.search.noResults", comment: "No Journal search results")
                        )
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(matches) { match in
                            NavigationLink(value: match.entry) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.entry.effectiveDate.formatted(date: .long, time: .shortened))
                                        .font(.headline)
                                    Text(highlightedPreview(in: match.entry.content))
                                        .lineLimit(2)
                                        .foregroundStyle(.secondary)
                                    Text(
                                        String(
                                            format: NSLocalizedString("journal.search.matchCount", comment: "Matches in Journal entry"),
                                            match.count
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("journal.search.title", comment: "Search Journal title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: JournalEntry.self) { entry in
                JournalEntryEditorView(entry: entry)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.done", comment: "Done")) {
                        closeSheet()
                    }
                }
            }
        }
        .confirmationDialog(
            NSLocalizedString("journal.search.replaceConfirm.title", comment: "Confirm Journal replacement"),
            isPresented: $showReplaceConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                NSLocalizedString("journal.search.replaceAll", comment: "Replace all Journal matches"),
                role: .destructive,
                action: replaceAll
            )
            Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {}
        } message: {
            Text(
                String(
                    format: NSLocalizedString("journal.search.replaceConfirm.message", comment: "Confirm Journal replacement message"),
                    totalMatchCount
                )
            )
        }
        .alert(
            NSLocalizedString("journal.search.replaceComplete.title", comment: "Journal replacement complete"),
            isPresented: $showReplacementResult
        ) {
            Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
        } message: {
            Text(
                String(
                    format: NSLocalizedString("journal.search.replaceComplete.message", comment: "Journal replacements completed"),
                    replacementCount
                )
            )
        }
        .upgradePrompt(reason: $upgradePromptReason)
    }

    private func occurrenceCount(in text: String) -> Int {
        matchingRanges(in: text).count
    }

    private func highlightedPreview(in text: String) -> AttributedString {
        let ranges = matchingRanges(in: text)
        guard let firstRange = ranges.first else {
            return AttributedString(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let source = text as NSString
        let desiredStart = max(0, firstRange.location - 40)
        let desiredEnd = min(source.length, NSMaxRange(firstRange) + 160)
        let excerptRange = source.rangeOfComposedCharacterSequences(
            for: NSRange(location: desiredStart, length: desiredEnd - desiredStart)
        )
        let excerpt = NSMutableAttributedString(string: source.substring(with: excerptRange))
        let fullExcerptRange = NSRange(location: 0, length: excerpt.length)
        excerpt.mutableString.replaceOccurrences(of: "\n", with: " ", range: fullExcerptRange)
        excerpt.mutableString.replaceOccurrences(
            of: "\r",
            with: " ",
            range: NSRange(location: 0, length: excerpt.length)
        )

        for range in ranges {
            let intersection = NSIntersectionRange(range, excerptRange)
            guard intersection.length > 0 else { continue }
            excerpt.addAttributes(
                [
                    .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.55),
                    .foregroundColor: UIColor.label
                ],
                range: NSRange(
                    location: intersection.location - excerptRange.location,
                    length: intersection.length
                )
            )
        }

        if excerptRange.location > 0 {
            excerpt.insert(NSAttributedString(string: "…"), at: 0)
        }
        if NSMaxRange(excerptRange) < source.length {
            excerpt.append(NSAttributedString(string: "…"))
        }
        return AttributedString(excerpt)
    }

    private func matchingRanges(in text: String) -> [NSRange] {
        guard !searchText.isEmpty else { return [] }
        var ranges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: (text as NSString).length)
        let options: NSString.CompareOptions = isCaseSensitive ? [] : [.caseInsensitive]
        while searchRange.length > 0 {
            let range = (text as NSString).range(of: searchText, options: options, range: searchRange)
            guard range.location != NSNotFound else { break }
            ranges.append(range)
            let nextLocation = range.location + max(range.length, 1)
            searchRange = NSRange(
                location: nextLocation,
                length: (text as NSString).length - nextLocation
            )
        }
        return ranges
    }

    private func replaceAll() {
        var replaced = 0
        for match in matches {
            let mutable = NSMutableAttributedString(attributedString: match.entry.attributedContent)
            let ranges = matchingRanges(in: mutable.string)
            for range in ranges.reversed() {
                mutable.replaceCharacters(in: range, with: replacementText)
                replaced += 1
            }
            match.entry.attributedContent = mutable
            match.entry.modifiedDate = Date()
        }
        journal.modifiedDate = Date()
        WriteCoalescer.shared.requestSave(reason: "journal-search-replace-all")
        replacementCount = replaced
        showReplacementResult = true
    }

    private func closeSheet() {
        dismiss()
        dismissPresentedSheetOnCatalyst()
    }
}

struct JournalSpellingView: View {
    private struct EntryIssues: Identifiable {
        let entry: JournalEntry
        let words: [String]

        var id: UUID { entry.id }
    }

    let journal: Journal
    @Environment(\.dismiss) private var dismiss
    @State private var issues: [EntryIssues] = []
    @State private var isScanning = true

    var body: some View {
        NavigationStack {
            Group {
                if isScanning {
                    ProgressView()
                } else if issues.isEmpty {
                    ContentUnavailableView(
                        NSLocalizedString("journal.spelling.none.title", comment: "No Journal spelling issues"),
                        systemImage: "checkmark.circle",
                        description: Text(
                            NSLocalizedString("journal.spelling.none.message", comment: "No Journal spelling issues message")
                        )
                    )
                } else {
                    List(issues) { issue in
                        NavigationLink(value: issue.entry) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(issue.entry.effectiveDate.formatted(date: .long, time: .omitted))
                                Text(issue.words.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("journal.spelling.title", comment: "Check Journal spelling title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: JournalEntry.self) { entry in
                JournalEntryEditorView(entry: entry)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.done", comment: "Done")) {
                        closeSheet()
                    }
                }
            }
        }
        .task {
            scanJournal()
        }
    }

    private func scanJournal() {
        let checker = UITextChecker()
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        issues = journal.activeEntries(inYear: journal.resolvedYear())
            .compactMap { entry in
                let text = entry.content
                let source = text as NSString
                var location = 0
                var words: [String] = []
                while location < source.length {
                    let range = checker.rangeOfMisspelledWord(
                        in: text,
                        range: NSRange(location: location, length: source.length - location),
                        startingAt: location,
                        wrap: false,
                        language: language
                    )
                    guard range.location != NSNotFound else { break }
                    let word = source.substring(with: range)
                    if !words.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
                        words.append(word)
                    }
                    location = range.location + max(range.length, 1)
                }
                return words.isEmpty ? nil : EntryIssues(entry: entry, words: words)
            }
            .sorted { $0.entry.effectiveDate > $1.entry.effectiveDate }
        isScanning = false
    }

    private func closeSheet() {
        dismiss()
        dismissPresentedSheetOnCatalyst()
    }
}
