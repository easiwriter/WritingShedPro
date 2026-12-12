import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers
import PhotosUI

struct JournalView: View {
    private struct HeaderFooterDraft {
        var headerLeft = ""
        var headerCenter = ""
        var headerRight = ""
        var footerLeft = ""
        var footerCenter = ""
        var footerRight = ""
        var headerInsertTarget: HeaderFooterField = .left
        var footerInsertTarget: HeaderFooterField = .left
    }

    private enum Section: String, CaseIterable {
        case timeline
        case calendar
        case statistics

        var title: String {
            switch self {
            case .timeline:
                return NSLocalizedString("journal.timeline", comment: "Journal timeline")
            case .calendar:
                return NSLocalizedString("journal.calendar", comment: "Journal calendar")
            case .statistics:
                return NSLocalizedString("journal.statistics", comment: "Journal statistics")
            }
        }
    }

    @Bindable var journal: Journal
    @Environment(\.modelContext) private var modelContext
    @Environment(ContentViewState.self) private var contentViewState
    @State private var section: Section = .calendar
    @State private var displayedMonth = Date()
    @State private var selectedDate = Date()
    @State private var errorMessage = ""
    @State private var showError = false
    @State private var showTimelineSearch = false
    @State private var showPagePreview = false
    @State private var showHeaderFooterEditor = false
    @State private var showHeaderFooterWarning = false
    @State private var headerFooterDraft = HeaderFooterDraft()
    @State private var upgradePromptReason: UpgradePromptReason?

    private let calendar = Calendar.current

    init(journal: Journal) {
        self.journal = journal
        let initialDate = journal.dateInYear(matching: Date())
        _displayedMonth = State(initialValue: initialDate)
        _selectedDate = State(initialValue: initialDate)
    }

    private var journalYear: Int {
        journal.resolvedYear(calendar: calendar)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) {
                ForEach(Section.allCases, id: \.self) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            switch section {
            case .timeline:
                timelineView
            case .calendar:
                calendarView
            case .statistics:
                statisticsView
            }
        }
        .navigationTitle(journal.name)
        .toolbar {
            if section == .timeline {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showTimelineSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel(
                        NSLocalizedString("journal.search.all", comment: "Search and replace in Journal")
                    )
                    Button {
                        openPagePreview()
                    } label: {
                        Image(systemName: "eye")
                    }
                    .accessibilityLabel(
                        NSLocalizedString("journal.preview", comment: "Preview Journal pages")
                    )
                    Button {
                        printTimeline()
                    } label: {
                        Image(systemName: "printer")
                    }
                    .accessibilityLabel(NSLocalizedString("button.print", comment: "Print"))

                    Button {
                        openHeaderFooterEditor()
                    } label: {
                        Image(systemName: "rectangle.and.pencil.and.ellipsis")
                    }
                    .accessibilityLabel(
                        NSLocalizedString("headerFooter.accessibility", comment: "Edit headers and footers")
                    )
                    .help(NSLocalizedString("headerFooter.help", comment: "Edit page headers and footers"))
                }
            }
        }
        .alert(NSLocalizedString("journal.error.title", comment: "Journal error"), isPresented: $showError) {
            Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
        .sheet(isPresented: $showTimelineSearch) {
            JournalSearchView(journal: journal)
        }
        .sheet(isPresented: $showHeaderFooterEditor) {
            headerFooterSheet
        }
        .fullScreenCover(isPresented: $showPagePreview) {
            ManuscriptPreviewView(
                pdfData: nil,
                title: NSLocalizedString("journal.preview.title", comment: "Journal page preview title"),
                isPresented: $showPagePreview,
                pdfGenerator: makePagePreviewGenerator()
            )
        }
        .alert(
            NSLocalizedString("headerFooter.notEnabled.title", comment: "Headers and footers not enabled"),
            isPresented: $showHeaderFooterWarning
        ) {
            Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
        } message: {
            Text(
                NSLocalizedString(
                    "headerFooter.notEnabled.message",
                    comment: "Enable headers or footers in Page Setup before editing their content"
                )
            )
        }
        .upgradePrompt(reason: $upgradePromptReason)
        .onAppear {
            guard journal.year == nil else { return }
            journal.year = journal.resolvedYear(calendar: calendar)
            WriteCoalescer.shared.requestSave(reason: "journal-year-backfill")
        }
    }

    struct JournalExportSheet: View {
        @Bindable var journal: Journal
        @Environment(\.dismiss) private var dismiss
        @Environment(\.modelContext) private var modelContext
        @State private var useDateRange = false
        @State private var startDate = Date()
        @State private var endDate = Date()
        @State private var shareURL: URL?
        @State private var errorMessage = ""
        @State private var showError = false
        @State private var upgradePromptReason: UpgradePromptReason?

        init(journal: Journal) {
            self.journal = journal
            let range = journal.dateRange()
            _startDate = State(initialValue: range.lowerBound)
            _endDate = State(initialValue: range.upperBound)
        }

        var body: some View {
            NavigationStack {
                Form {
                    dateRangeSection
                    exportActionsSection
                }
                .navigationTitle(NSLocalizedString("journal.export", comment: "Export Journal"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(NSLocalizedString("common.done", comment: "Done")) {
                            dismiss()
                            dismissPresentedSheetOnCatalyst()
                        }
                    }
                }
            }
            .sheet(item: shareItemBinding) { item in
                ShareSheet(urls: [item.url])
            }
            .alert(NSLocalizedString("journal.error.title", comment: "Journal error"), isPresented: $showError) {
                Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
            .upgradePrompt(reason: $upgradePromptReason)
        }

        private var dateRangeSection: some View {
            SwiftUI.Section {
                Toggle(
                    NSLocalizedString("journal.export.limitDates", comment: "Limit journal export by date"),
                    isOn: $useDateRange
                )
                if useDateRange {
                    DatePicker(
                        NSLocalizedString("journal.export.from", comment: "Journal export start date"),
                        selection: $startDate,
                        in: journal.dateRange(),
                        displayedComponents: .date
                    )
                    DatePicker(
                        NSLocalizedString("journal.export.to", comment: "Journal export end date"),
                        selection: $endDate,
                        in: startDate...journal.dateRange().upperBound,
                        displayedComponents: .date
                    )
                }
            }
        }

        private var exportActionsSection: some View {
            SwiftUI.Section {
                Button(action: exportDOCX) {
                    Label("DOCX", systemImage: "doc.richtext")
                }
                Button(action: printJournal) {
                    Label(
                        NSLocalizedString("journal.export.pdfPrint", comment: "PDF and print journal"),
                        systemImage: "printer"
                    )
                }
                Button(action: exportBackup) {
                    Label(
                        NSLocalizedString("journal.backup.export", comment: "Export Journal backup"),
                        systemImage: "archivebox"
                    )
                }
            }
        }

        private var shareItemBinding: Binding<ShareURL?> {
            Binding(
                get: { shareURL.map { ShareURL(url: $0) } },
                set: { if $0 == nil { shareURL = nil } }
            )
        }

        private var range: (Date?, Date?) {
            useDateRange ? (startDate, endDate) : (nil, nil)
        }

        private func exportDOCX() {
            guard EntitlementManager.shared.canExportJournal() else {
                upgradePromptReason = .exportBlocked(projectType: .blank)
                return
            }
            do {
                let data = try JournalExportService.docxData(
                    for: journal,
                    from: range.0,
                    through: range.1,
                    modelContext: modelContext
                )
                guard let url = ShareService.shared.createShareableFile(
                    data: data,
                    filename: "\(journal.name).docx",
                    contentType: UTType("org.openxmlformats.wordprocessingml.document") ?? .data
                ) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                shareURL = url
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }

        private func printJournal() {
            guard EntitlementManager.shared.canPrintJournal() else {
                upgradePromptReason = .printBlocked(projectType: .blank)
                return
            }
            do {
                let content = try JournalExportService.assembledContent(
                    for: journal,
                    from: range.0,
                    through: range.1
                )
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                      let controller = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
                    throw CocoaError(.featureUnsupported)
                }
                PrintService.printAttributedContent(
                    content,
                    title: journal.name,
                    author: journal.author,
                    pageSetup: journal.pageSetup,
                    from: controller
                ) { _, error in
                    if let error {
                        errorMessage = error.localizedDescription
                        showError = true
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }

        private func exportBackup() {
            do {
                let data = try JournalBackupService.export(journal)
                guard let url = ShareService.shared.createShareableFile(
                    data: data,
                    filename: "\(journal.name).journal.json",
                    contentType: .json
                ) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                shareURL = url
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    private struct ShareURL: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private var calendarView: some View {
        ScrollView {
            VStack(spacing: 16) {
                monthHeader
                monthGrid
                selectedDayEntries
            }
            .padding(.horizontal)
        }
    }

    private var headerFooterSheet: some View {
        HeaderFooterDialog(
            headerEnabled: journal.pageSetup?.hasHeaders ?? false,
            footerEnabled: journal.pageSetup?.hasFooters ?? false,
            headerLeft: $headerFooterDraft.headerLeft,
            headerCenter: $headerFooterDraft.headerCenter,
            headerRight: $headerFooterDraft.headerRight,
            footerLeft: $headerFooterDraft.footerLeft,
            footerCenter: $headerFooterDraft.footerCenter,
            footerRight: $headerFooterDraft.footerRight,
            headerInsertTarget: $headerFooterDraft.headerInsertTarget,
            footerInsertTarget: $headerFooterDraft.footerInsertTarget,
            showHeaderElementPicker: .constant(false),
            showFooterElementPicker: .constant(false),
            isPresented: $showHeaderFooterEditor,
            headerFooterElements: [],
            onCancel: { showHeaderFooterEditor = false },
            onSave: saveHeaderFooter
        )
    }

    private var monthHeader: some View {
        HStack(spacing: 12) {
            Button {
                changeMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(calendar.component(.month, from: displayedMonth) == 1)
            Button {
                let date = journal.dateInYear(matching: Date(), calendar: calendar)
                displayedMonth = date
                selectedDate = date
            } label: {
                Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
            }
            Button {
                changeMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(calendar.component(.month, from: displayedMonth) == 12)
        }
        .frame(maxWidth: .infinity)
    }

    private var monthGrid: some View {
        let days = calendarDays(for: displayedMonth)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                if let date {
                    let hasEntries = !entries(on: date).isEmpty
                    let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                    Button {
                        selectedDate = date
                    } label: {
                        Text(date.formatted(.dateTime.day()))
                            .foregroundStyle(hasEntries ? Color.white : Color.primary)
                            .frame(width: 32, height: 32)
                            .background(hasEntries ? Color.accentColor : Color.clear, in: Circle())
                            .overlay {
                                if isSelected {
                                    Circle()
                                        .stroke(Color.accentColor, lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
                } else {
                    Color.clear.frame(height: 34)
                }
            }
        }
    }

    private var selectedDayEntries: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(selectedDate.formatted(date: .complete, time: .omitted))
                    .font(.headline)
                Spacer()
                Button {
                    createEntry(on: selectedDate)
                } label: {
                    Label(NSLocalizedString("journal.newEntry", comment: "New journal entry"), systemImage: "plus")
                }
            }

            let dayEntries = entries(on: selectedDate)
            if dayEntries.isEmpty {
                ContentUnavailableView(
                    NSLocalizedString("journal.noEntries.title", comment: "No journal entries"),
                    systemImage: "book.closed",
                    description: Text(NSLocalizedString("journal.noEntries.message", comment: "No entries for selected day"))
                )
            } else {
                ForEach(dayEntries) { entry in
                    NavigationLink(value: entry) {
                        entryRow(entry)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var timelineView: some View {
        let entries = journal.activeEntries(inYear: journalYear, calendar: calendar).sorted {
            if $0.effectiveDate == $1.effectiveDate {
                return $0.createdDate > $1.createdDate
            }
            return $0.effectiveDate > $1.effectiveDate
        }

        return Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    NSLocalizedString("journal.timeline.empty.title", comment: "Empty Journal timeline"),
                    systemImage: "list.bullet.rectangle",
                    description: Text(
                        NSLocalizedString("journal.timeline.empty.message", comment: "Empty Journal timeline message")
                    )
                )
            } else {
                List(entries) { entry in
                    NavigationLink(value: entry) {
                        entryRow(entry)
                    }
                }
            }
        }
    }

    private var statisticsView: some View {
        let entries = journal.activeEntries(inYear: journalYear, calendar: calendar)
        let referenceDate = journal.dateInYear(matching: Date(), calendar: calendar)
        let monthEntries = entries.filter {
            calendar.isDate($0.effectiveDate, equalTo: referenceDate, toGranularity: .month)
        }
        let uniqueDays = Set(entries.map {
            calendar.dateComponents([.year, .month, .day], from: $0.effectiveDate)
        }).count

        return List {
            statisticRow(NSLocalizedString("journal.statistics.entries", comment: "Total entries"), value: entries.count)
            statisticRow(NSLocalizedString("journal.statistics.days", comment: "Days with entries"), value: uniqueDays)
            statisticRow(NSLocalizedString("journal.statistics.monthEntries", comment: "Entries this month"), value: monthEntries.count)
            statisticRow(NSLocalizedString("journal.statistics.monthWords", comment: "Words this month"), value: wordCount(in: monthEntries))
            statisticRow(NSLocalizedString("journal.statistics.yearEntries", comment: "Entries this year"), value: entries.count)
            statisticRow(NSLocalizedString("journal.statistics.yearWords", comment: "Words this year"), value: wordCount(in: entries))
            statisticRow(NSLocalizedString("journal.statistics.lifetimeWords", comment: "Lifetime journal words"), value: wordCount(in: entries))
        }
    }

    private func statisticRow(_ title: String, value: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.formatted())
                .foregroundStyle(.secondary)
        }
    }

    private func entryRow(_ entry: JournalEntry) -> some View {
        let images = timelineImages(in: entry)

        return VStack(alignment: .leading, spacing: 4) {
            Text(entry.displayDate.formatted(date: .long, time: .shortened))
                .font(.headline)
            Text(entry.content.trimmingCharacters(in: .whitespacesAndNewlines))
                .lineLimit(2)
                .foregroundStyle(.secondary)
            if !images.isEmpty {
                HStack(spacing: 8) {
                    ForEach(images.indices, id: \.self) { index in
                        Image(uiImage: images[index])
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 112)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func timelineImages(in entry: JournalEntry) -> [UIImage] {
        var images: [UIImage] = []
        let content = entry.attributedContent
        content.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: content.length)
        ) { value, _, stop in
            guard let attachment = value as? ImageAttachment,
                  let image = attachment.image ?? attachment.imageData.flatMap(UIImage.init(data:)) else {
                return
            }
            images.append(image)
            if images.count == 3 {
                stop.pointee = true
            }
        }
        return images
    }

    private var weekdaySymbols: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        return Array(symbols[offset...] + symbols[..<offset])
    }

    private func calendarDays(for month: Date) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let dayRange = calendar.range(of: .day, in: .month, for: month) else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + dayRange.compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: interval.start)
        }.map(Optional.some)
    }

    private func entries(on date: Date) -> [JournalEntry] {
        journal.activeEntries(inYear: journalYear, calendar: calendar)
            .filter { calendar.isDate($0.effectiveDate, inSameDayAs: date) }
            .sorted { $0.createdDate < $1.createdDate }
    }

    private func changeMonth(by value: Int) {
        if let date = calendar.date(byAdding: .month, value: value, to: displayedMonth),
           calendar.component(.year, from: date) == journalYear {
            displayedMonth = date
        }
    }

    private func printTimeline() {
        guard EntitlementManager.shared.canPrintJournal() else {
            upgradePromptReason = .printBlocked(projectType: .blank)
            return
        }
        do {
            let content = try JournalExportService.assembledContent(
                for: journal,
                from: nil,
                through: nil
            )
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let controller = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
                throw CocoaError(.featureUnsupported)
            }
            PrintService.printAttributedContent(
                content,
                title: journal.name,
                author: journal.author,
                pageSetup: journal.pageSetup,
                from: controller
            ) { _, error in
                if let error {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func openPagePreview() {
        guard EntitlementManager.shared.canPrintJournal() else {
            upgradePromptReason = .printBlocked(projectType: .blank)
            return
        }
        showPagePreview = true
    }

    @MainActor
    private func makePagePreviewGenerator() -> @MainActor (@escaping (Double, String) -> Void) async -> Data? {
        let journal = journal
        return { report in
            do {
                report(
                    0.1,
                    NSLocalizedString("manuscript.preview.layouting", comment: "Laying out preview pages")
                )
                let content = try JournalExportService.assembledContent(
                    for: journal,
                    from: nil,
                    through: nil
                )
                report(
                    0.5,
                    NSLocalizedString("manuscript.preview.generating", comment: "Generating preview")
                )
                let data = PrintService.generateAttributedContentPDF(
                    content,
                    title: journal.name,
                    author: journal.author,
                    pageSetup: journal.pageSetup
                )
                report(1, NSLocalizedString("journal.preview", comment: "Preview Journal pages"))
                return data
            } catch {
                return nil
            }
        }
    }

    private func openHeaderFooterEditor() {
        guard EntitlementManager.shared.canModifyJournal() else {
            upgradePromptReason = .journalLimit
            return
        }
        guard let pageSetup = journal.pageSetup,
              pageSetup.hasHeaders || pageSetup.hasFooters else {
            showHeaderFooterWarning = true
            return
        }
        headerFooterDraft.headerLeft = pageSetup.headerLeft ?? ""
        headerFooterDraft.headerCenter = pageSetup.headerCenter ?? ""
        headerFooterDraft.headerRight = pageSetup.headerRight ?? ""
        headerFooterDraft.footerLeft = pageSetup.footerLeft ?? ""
        headerFooterDraft.footerCenter = pageSetup.footerCenter ?? ""
        headerFooterDraft.footerRight = pageSetup.footerRight ?? ""
        showHeaderFooterEditor = true
    }

    private func saveHeaderFooter(_ values: HeaderFooterValues) {
        guard let pageSetup = journal.pageSetup else { return }
        pageSetup.headerLeft = values.headerLeft
        pageSetup.headerCenter = values.headerCenter
        pageSetup.headerRight = values.headerRight
        pageSetup.footerLeft = values.footerLeft
        pageSetup.footerCenter = values.footerCenter
        pageSetup.footerRight = values.footerRight
        journal.modifiedDate = Date()
        WriteCoalescer.shared.requestSave(reason: "journal-header-footer-save")
        showHeaderFooterEditor = false
    }

    private func createEntry(on date: Date) {
        do {
            let entry = try JournalService.createEntry(in: journal, on: date, modelContext: modelContext)
            contentViewState.navigationPath.append(entry)
        } catch JournalServiceError.mutationBlocked {
            upgradePromptReason = .journalLimit
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func wordCount(in entries: [JournalEntry]) -> Int {
        entries.reduce(0) { partial, entry in
            partial + entry.content.split(whereSeparator: \.isWhitespace).count
        }
    }
}

struct JournalEntryEditorView: View {
    private enum EditorSheet: Identifiable {
        case date
        case style

        var id: Self { self }
    }

    private enum InlineFormat {
        case bold
        case italic
        case underline
        case strikethrough
    }

    @State private var entry: JournalEntry
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StyleSheet.name) private var allStyleSheets: [StyleSheet]
    @State private var attributedText: NSAttributedString
    @State private var selectedRange = NSRange(location: 0, length: 0)
    @State private var editorSheet: EditorSheet?
    @State private var currentParagraphStyle: UIFont.TextStyle? = .body
    @State private var showSearchBar = false
    @State private var showSpellingBar = false
    @State private var showInvisibles = false
    @State private var editorZoomScale: CGFloat = 1
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showImageSourcePicker = false
    @State private var showImageImporter = false
    @State private var imageImportError = ""
    @State private var showImageImportError = false
    @State private var showDeleteConfirmation = false
    @State private var selectedImage: ImageAttachment?
    @State private var imageToEdit: ImageAttachment?
    @State private var pendingImageInsertionLocation: Int?
    @State private var undoStack: [NSAttributedString] = []
    @State private var redoStack: [NSAttributedString] = []
    @State private var lastCommittedContent: NSAttributedString
    @State private var lastTypingUndoRegistration: Date?
    @State private var isApplyingUndoRedo = false
    @State private var searchManager = InEditorSearchManager()
    @State private var spellingManager = DocumentSpellingManager()
    @StateObject private var textViewCoordinator = TextViewCoordinator()

    init(entry: JournalEntry) {
        _entry = State(initialValue: entry)
        let content = entry.attributedContent
        _attributedText = State(initialValue: content)
        _lastCommittedContent = State(initialValue: content)
    }

    var body: some View {
        VStack(spacing: 0) {
            entryNavigationHeader
            editorControls

            InEditorSearchBar(
                manager: searchManager,
                isVisible: $showSearchBar
            )

            DocumentSpellingBar(
                manager: spellingManager,
                isVisible: $showSpellingBar,
                canReplace: canEdit,
                onReplace: replaceCurrentSpellingIssue,
                onIgnore: { spellingManager.ignoreCurrentIssue() },
                onIgnoreAll: { spellingManager.ignoreAllOccurrencesOfCurrentWord() },
                onRescan: scanDocumentSpelling,
                onClose: { spellingManager.disconnect() }
            )

            GeometryReader { geometry in
                FormattedTextEditor(
                    attributedText: $attributedText,
                    selectedRange: $selectedRange,
                    textViewCoordinator: textViewCoordinator,
                    showInvisibles: showInvisibles,
                    showLineNumbers: false,
                    isEditable: canEdit,
                    onTextChange: { change in
                        handleEditorTextChange(change)
                    },
                    onSelectionChange: { range in
                        selectedRange = range
                        currentParagraphStyle = TextFormatter.getCurrentStyle(
                            in: attributedText,
                            at: range
                        )
                    },
                    onImageTapped: { attachment, _, position in
                        selectedImage = attachment
                        selectedRange = NSRange(location: position, length: 1)
                    },
                    onClearImageSelection: {
                        selectedImage = nil
                    },
                    onImageCutRequested: { attachment, position in
                        deleteImage(attachment, at: position)
                    },
                    onTabPressed: insertTab,
                    onShiftTabPressed: { adjustIndent(by: -18) },
                    zoomScale: editorZoomScale,
                    onZoomScaleChange: setZoom
                )
                .frame(
                    width: geometry.size.width / editorZoomScale,
                    height: geometry.size.height / editorZoomScale
                )
                .scaleEffect(editorZoomScale, anchor: .topLeading)
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height,
                    alignment: .topLeading
                )
            }

            if canEdit {
                formattingToolbar
            }
        }
        .navigationTitle(entry.journal?.name ?? entry.displayName())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    performUndo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .accessibilityLabel(NSLocalizedString("fileEdit.undo.accessibility", comment: "Undo"))
                .keyboardShortcut("z", modifiers: .command)
                .disabled(undoStack.isEmpty || !canEdit)

                Button {
                    performRedo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .accessibilityLabel(NSLocalizedString("fileEdit.redo.accessibility", comment: "Redo"))
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(redoStack.isEmpty || !canEdit)

                Button {
                    toggleSearch()
                } label: {
                    Image(systemName: showSearchBar ? "magnifyingglass.circle.fill" : "magnifyingglass")
                }
                .accessibilityLabel(
                    NSLocalizedString("journal.editor.search", comment: "Search and replace Journal entry")
                )
                .disabled(!canEdit)

                Button {
                    editorSheet = .date
                } label: {
                    Label(
                        NSLocalizedString("journal.changeDate", comment: "Change journal entry date"),
                        systemImage: "calendar"
                    )
                }
                .disabled(!EntitlementManager.shared.canModifyJournal())
            }
            ToolbarItemGroup(placement: .secondaryAction) {
                Button {
                    showImagePicker()
                } label: {
                    Label(
                        NSLocalizedString("toolbar.insertImage", comment: "Insert image"),
                        systemImage: "photo"
                    )
                }
                Toggle(isOn: $showInvisibles) {
                    Label(
                        NSLocalizedString("fileEdit.showInvisibles", comment: "Show invisibles"),
                        systemImage: "paragraphsign"
                    )
                }
                Button {
                    startDocumentSpellingCheck()
                } label: {
                    Label(
                        NSLocalizedString("spelling.checkDocument", comment: "Check document spelling"),
                        systemImage: "text.badge.checkmark"
                    )
                }
                .disabled(!canEdit)
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label(
                        NSLocalizedString("journal.entry.delete", comment: "Delete journal entry"),
                        systemImage: "trash"
                    )
                }
            }
        }
        .fileImporter(
            isPresented: $showImageImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false,
            onCompletion: handleImageImport
        )
        .photosPicker(
            isPresented: $showPhotosPicker,
            selection: $selectedPhotoItem,
            matching: .images
        )
        .confirmationDialog(
            NSLocalizedString("fileEdit.chooseImageSource.title", comment: "Choose image source"),
            isPresented: $showImageSourcePicker,
            titleVisibility: .visible
        ) {
            Button(NSLocalizedString("fileEdit.chooseImageSource.photos", comment: "Choose Photos")) {
                showPhotosPicker = true
            }
            Button(NSLocalizedString("fileEdit.chooseImageSource.files", comment: "Choose Files")) {
                showImageImporter = true
            }
            Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {}
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    insertImage(data)
                } catch {
                    presentImageImportError(error)
                }
                selectedPhotoItem = nil
            }
        }
        .alert(
            NSLocalizedString("journal.error.title", comment: "Journal error"),
            isPresented: $showImageImportError
        ) {
            Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
        } message: {
            Text(imageImportError)
        }
        .confirmationDialog(
            NSLocalizedString("journal.entry.delete.title", comment: "Delete journal entry confirmation"),
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                NSLocalizedString("journal.entry.delete", comment: "Delete journal entry"),
                role: .destructive,
                action: deleteEntry
            )
            Button(NSLocalizedString("common.cancel", comment: "Cancel"), role: .cancel) {}
        } message: {
            Text(NSLocalizedString("journal.entry.delete.message", comment: "Delete journal entry warning"))
        }
        .sheet(item: $editorSheet) { sheet in
            switch sheet {
            case .style:
                StylePickerSheet(
                    currentStyle: $currentParagraphStyle,
                    onStyleSelected: applyParagraphStyle,
                    onClose: { editorSheet = nil },
                    project: nil,
                    styleSheet: allStyleSheets.first {
                        $0.id == entry.journal?.styleSheetID
                    }
                )
            case .date:
                ChangeJournalEntryDateSheet(entry: entry) {
                    editorSheet = nil
                }
            }
        }
        .sheet(item: $imageToEdit) { attachment in
            ImageStyleEditorView(
                imageData: attachment.imageData ?? attachment.image?.pngData(),
                scale: attachment.scale,
                alignment: attachment.alignment,
                hasCaption: attachment.hasCaption,
                captionPrefix: attachment.captionPrefix ?? "Figure",
                captionText: attachment.captionText ?? "",
                captionStyle: attachment.captionStyle ?? "UICTFontTextStyleCaption1",
                imageStyleName: attachment.imageStyleName,
                spacingAbove: attachment.spacingAbove,
                spacingBelow: attachment.spacingBelow,
                borderStyle: attachment.borderStyle,
                borderPadding: attachment.borderPadding,
                availableCaptionStyles: journalCaptionStyles,
                availableImageStyles: journalStyleSheet?.imageStyles ?? [],
                styleSheet: journalStyleSheet,
                onApply: { values in
                    updateImage(attachment, with: values)
                    imageToEdit = nil
                },
                onCancel: {
                    imageToEdit = nil
                }
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                WriteCoalescer.shared.requestSave(reason: "journal-entry-scene-change")
            }
        }
        .onDisappear {
            searchManager.disconnect()
            spellingManager.disconnect()
            WriteCoalescer.shared.requestSave(reason: "journal-entry-close")
        }
        .background {
            Button("") {
                openSearch()
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
    }

    private var canEdit: Bool {
        EntitlementManager.shared.canModifyJournal()
    }

    private var orderedJournalEntries: [JournalEntry] {
        guard let journal = entry.journal else { return [entry] }
        let calendar = Calendar.current
        let year = journal.resolvedYear(calendar: calendar)
        return journal.activeEntries(inYear: year, calendar: calendar).sorted {
            if $0.effectiveDate != $1.effectiveDate {
                return $0.effectiveDate < $1.effectiveDate
            }
            if $0.createdDate != $1.createdDate {
                return $0.createdDate < $1.createdDate
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private var adjacentEntries: (previous: JournalEntry?, next: JournalEntry?) {
        let entries = orderedJournalEntries
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else {
            return (nil, nil)
        }
        let previous = index > entries.startIndex ? entries[index - 1] : nil
        let next = index < entries.index(before: entries.endIndex) ? entries[index + 1] : nil
        return (previous, next)
    }

    private var entryNavigationHeader: some View {
        let adjacent = adjacentEntries
        return HStack(spacing: 8) {
            Button {
                if let previous = adjacent.previous {
                    navigate(to: previous)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 28, height: 28)
            }
            .disabled(adjacent.previous == nil)
            .accessibilityLabel(
                NSLocalizedString("journal.entry.previous", comment: "Previous Journal entry")
            )

            Text(entry.displayDate.formatted(date: .long, time: .shortened))
                .font(.headline)
                .multilineTextAlignment(.center)

            Button {
                if let next = adjacent.next {
                    navigate(to: next)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 28, height: 28)
            }
            .disabled(adjacent.next == nil)
            .accessibilityLabel(
                NSLocalizedString("journal.entry.next", comment: "Next Journal entry")
            )
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground))
    }

    private func navigate(to destination: JournalEntry) {
        guard destination.id != entry.id else { return }

        textViewCoordinator.flushPendingTyping?()
        searchManager.disconnect()
        spellingManager.disconnect()
        WriteCoalescer.shared.requestSave(reason: "journal-entry-navigation")

        entry = destination
        let content = destination.attributedContent
        attributedText = content
        lastCommittedContent = content
        selectedRange = NSRange(location: 0, length: 0)
        selectedImage = nil
        imageToEdit = nil
        undoStack.removeAll()
        redoStack.removeAll()
        lastTypingUndoRegistration = nil
        showSearchBar = false
        showSpellingBar = false

        DispatchQueue.main.async {
            textViewCoordinator.textView?.setContentOffset(
                CGPoint(x: 0, y: -(textViewCoordinator.textView?.adjustedContentInset.top ?? 0)),
                animated: false
            )
        }
    }

    private var journalStyleSheet: StyleSheet? {
        allStyleSheets.first { $0.id == entry.journal?.styleSheetID }
    }

    private var journalCaptionStyles: [String] {
        let styles = journalStyleSheet?.textStyles?
            .filter { $0.name.contains("Caption") }
            .map(\.name)
            .sorted() ?? []
        return styles.isEmpty
            ? ["UICTFontTextStyleCaption1", "UICTFontTextStyleCaption2"]
            : styles
    }

    private func showImagePicker() {
        let sourceLength = textViewCoordinator.textView?.attributedText.length ?? attributedText.length
        let cursorLocation = textViewCoordinator.textView?.selectedRange.location ?? selectedRange.location
        pendingImageInsertionLocation = min(max(cursorLocation, 0), sourceLength)
        #if targetEnvironment(macCatalyst)
        showImageImporter = true
        #else
        showImageSourcePicker = true
        #endif
    }

    private var editorControls: some View {
        HStack(spacing: 8) {
            Text(wordCountText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                setZoom(editorZoomScale - 0.05)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            Text("\(Int(round(editorZoomScale * 100)))%")
                .font(.caption)
                .monospacedDigit()
                .frame(minWidth: 42)
            Button {
                setZoom(editorZoomScale + 0.05)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            Button {
                setZoom(1)
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var wordCountText: String {
        let count = attributedText.string.split(whereSeparator: \.isWhitespace).count
        let key = count == 1 ? "common.wordCountSingularFormat" : "common.wordCountPluralFormat"
        return String(format: NSLocalizedString(key, comment: "Word count"), count)
    }

    private var formattingToolbar: some View {
        let state = currentFormattingState
        return SwiftUIFormattingToolbar(
            onFormatAction: handleFormatAction,
            hasSelectedImage: selectedImage != nil,
            notesExist: false,
            indexEnabled: false,
            isBoldActive: state.bold,
            isItalicActive: state.italic,
            isUnderlineActive: state.underline,
            isStrikethroughActive: state.strikethrough,
            showsImageStyle: true,
            showsNotes: false,
            showsListControls: true
        )
    }

    private var currentFormattingState: (
        bold: Bool,
        italic: Bool,
        underline: Bool,
        strikethrough: Bool
    ) {
        guard attributedText.length > 0 else {
            return (false, false, false, false)
        }
        let location = min(
            selectedRange.length == 0 ? max(selectedRange.location - 1, 0) : selectedRange.location,
            attributedText.length - 1
        )
        let attributes = attributedText.attributes(at: location, effectiveRange: nil)
        let traits = (attributes[.font] as? UIFont).map(FontFaceResolver.traits)
        return (
            traits?.bold ?? false,
            traits?.italic ?? false,
            styleValueIsNonZero(attributes[.underlineStyle]),
            styleValueIsNonZero(attributes[.strikethroughStyle])
        )
    }

    private func handleFormatAction(_ action: SwiftUIFormattingToolbar.FormattingAction) {
        switch action {
        case .paragraphStyle:
            editorSheet = .style
        case .bold:
            applyInlineFormat(.bold)
        case .italic:
            applyInlineFormat(.italic)
        case .underline:
            applyInlineFormat(.underline)
        case .strikethrough:
            applyInlineFormat(.strikethrough)
        case .numberedList:
            applyList(.decimal)
        case .bulletedList:
            applyList(.bulletSymbols)
        case .insertTab:
            insertTab()
        case .increaseIndent:
            adjustIndent(by: 18)
        case .decreaseIndent:
            adjustIndent(by: -18)
        case .clearText:
            replaceContent(with: NSAttributedString(string: ""))
        case .toggleKeyboard:
            guard let textView = textViewCoordinator.textView else { return }
            textView.isFirstResponder ? textView.resignFirstResponder() : textView.becomeFirstResponder()
        case .imageStyle:
            imageToEdit = selectedImage
        case .notes, .addIndex:
            break
        }
    }

    private func applyInlineFormat(_ format: InlineFormat) {
        guard selectedRange.location != NSNotFound else { return }
        if selectedRange.length == 0 {
            textViewCoordinator.modifyTypingAttributes { textView in
                var attributes = textView.typingAttributes
                let font = attributes[.font] as? UIFont ?? .preferredFont(forTextStyle: .body)
                let traits = FontFaceResolver.traits(of: font)
                switch format {
                case .bold:
                    attributes[.font] = FontFaceResolver.resolvedFont(
                        from: font,
                        bold: !traits.bold,
                        italic: traits.italic
                    )
                    attributes[.explicitBold] = !traits.bold
                case .italic:
                    attributes[.font] = FontFaceResolver.resolvedFont(
                        from: font,
                        bold: traits.bold,
                        italic: !traits.italic
                    )
                    attributes[.explicitItalic] = !traits.italic
                case .underline:
                    attributes[.underlineStyle] = styleValueIsNonZero(attributes[.underlineStyle])
                        ? 0
                        : NSUnderlineStyle.single.rawValue
                case .strikethrough:
                    attributes[.strikethroughStyle] = styleValueIsNonZero(attributes[.strikethroughStyle])
                        ? 0
                        : NSUnderlineStyle.single.rawValue
                }
                textView.typingAttributes = attributes
            }
            return
        }

        let updated: NSAttributedString
        switch format {
        case .bold:
            updated = TextFormatter.toggleBold(in: attributedText, range: selectedRange)
        case .italic:
            updated = TextFormatter.toggleItalic(in: attributedText, range: selectedRange)
        case .underline:
            updated = TextFormatter.toggleUnderline(in: attributedText, range: selectedRange)
        case .strikethrough:
            updated = TextFormatter.toggleStrikethrough(in: attributedText, range: selectedRange)
        }
        replaceContent(with: updated)
    }

    private func applyParagraphStyle(_ style: UIFont.TextStyle) {
        let range = paragraphRange
        if range.length > 0 {
            replaceContent(with: TextFormatter.applyStyle(style, to: attributedText, range: range))
        }
        textViewCoordinator.modifyTypingAttributes { textView in
            textView.typingAttributes.merge(
                TextFormatter.getTypingAttributes(for: style),
                uniquingKeysWith: { _, newValue in newValue }
            )
        }
        currentParagraphStyle = style
    }

    private func applyList(_ format: NumberFormat) {
        let mutable = NSMutableAttributedString(attributedString: attributedText)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.firstLineHeadIndent = 36
        paragraphStyle.headIndent = 36
        let styleName = format == .bulletSymbols ? "list-bullet" : "list-numbered"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.preferredFont(forTextStyle: .body),
            .paragraphStyle: paragraphStyle,
            .textStyle: styleName,
            .numberFormat: format.rawValue
        ]
        let range = paragraphRange
        if range.length == 0 {
            mutable.insert(
                NSAttributedString(string: "\u{200B}", attributes: attributes),
                at: range.location
            )
            selectedRange = NSRange(location: range.location + 1, length: 0)
        } else {
            mutable.addAttributes(attributes, range: range)
        }
        replaceContent(with: mutable)
        if let textView = textViewCoordinator.textView {
            textView.typingAttributes.merge(
                attributes,
                uniquingKeysWith: { _, newValue in newValue }
            )
        }
    }

    private func adjustIndent(by amount: CGFloat) {
        let range = paragraphRange
        let mutable = NSMutableAttributedString(attributedString: attributedText)
        mutable.enumerateAttribute(.paragraphStyle, in: range) { value, subrange, _ in
            let style = ((value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle)
                ?? NSMutableParagraphStyle()
            style.headIndent = max(0, style.headIndent + amount)
            style.firstLineHeadIndent = max(0, style.firstLineHeadIndent + amount)
            mutable.addAttribute(.paragraphStyle, value: style, range: subrange)
        }
        replaceContent(with: mutable)
    }

    private var paragraphRange: NSRange {
        let safeLocation = min(selectedRange.location, attributedText.length)
        let safeLength = min(selectedRange.length, attributedText.length - safeLocation)
        return (attributedText.string as NSString).paragraphRange(
            for: NSRange(location: safeLocation, length: safeLength)
        )
    }

    private func insertTab() {
        guard let textView = textViewCoordinator.textView,
              let range = textView.textRange(from: selectedRange) else { return }
        textView.replace(range, withText: "\t")
    }

    private func replaceContent(with content: NSAttributedString) {
        let currentContent = textViewCoordinator.textView?.attributedText ?? attributedText
        registerUndoSnapshot(currentContent)
        applyContent(content)
    }

    private func applyContent(_ content: NSAttributedString) {
        isApplyingUndoRedo = true
        attributedText = content
        if let textView = textViewCoordinator.textView {
            let selection = selectedRange
            textView.attributedText = content
            if NSMaxRange(selection) <= content.length {
                textView.selectedRange = selection
            } else {
                textView.selectedRange = NSRange(location: content.length, length: 0)
                selectedRange = textView.selectedRange
            }
        }
        lastCommittedContent = NSAttributedString(attributedString: content)
        persist(content)
        searchManager.notifyTextChanged()
        isApplyingUndoRedo = false
    }

    private func handleEditorTextChange(_ change: TextEditorChange) {
        guard !isApplyingUndoRedo else { return }
        let now = Date()
        let isTypingChange = change.range != nil && change.replacementText != nil
        let shouldRegisterUndo = !isTypingChange ||
            (lastTypingUndoRegistration.map { now.timeIntervalSince($0) > 0.75 } ?? true)
        if shouldRegisterUndo {
            registerUndoSnapshot(lastCommittedContent)
        }
        lastTypingUndoRegistration = isTypingChange ? now : nil
        let content = change.attributedText
        lastCommittedContent = NSAttributedString(attributedString: content)
        persist(content)
        searchManager.notifyTextChanged()
    }

    private func registerUndoSnapshot(_ content: NSAttributedString) {
        guard undoStack.last?.isEqual(to: content) != true else { return }
        undoStack.append(NSAttributedString(attributedString: content))
        if undoStack.count > 30 {
            undoStack.removeFirst(undoStack.count - 30)
        }
        redoStack.removeAll()
    }

    private func performUndo() {
        guard let previous = undoStack.popLast() else { return }
        lastTypingUndoRegistration = nil
        redoStack.append(NSAttributedString(attributedString: attributedText))
        applyContent(previous)
    }

    private func performRedo() {
        guard let next = redoStack.popLast() else { return }
        lastTypingUndoRegistration = nil
        undoStack.append(NSAttributedString(attributedString: attributedText))
        applyContent(next)
    }

    private func persist(_ content: NSAttributedString) {
        entry.attributedContent = content
        entry.journal?.modifiedDate = Date()
        WriteCoalescer.shared.requestSave(reason: "journal-entry-edit")
    }

    private func openSearch() {
        showSpellingBar = false
        spellingManager.disconnect()
        showSearchBar = true
        if let textView = textViewCoordinator.textView {
            searchManager.connect(to: textView)
        }
    }

    private func toggleSearch() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if showSearchBar {
                showSearchBar = false
                searchManager.disconnect()
            } else {
                openSearch()
            }
        }
    }

    private func startDocumentSpellingCheck() {
        showSearchBar = false
        searchManager.disconnect()
        showSpellingBar = true
        scanDocumentSpelling()
    }

    private func scanDocumentSpelling() {
        guard let textView = textViewCoordinator.textView else { return }
        spellingManager.connect(to: textView)
        spellingManager.scan(
            attributedText: textView.attributedText,
            startingAt: textView.selectedRange.location
        )
    }

    private func replaceCurrentSpellingIssue(with replacement: String) {
        guard canEdit,
              let issue = spellingManager.currentIssue,
              NSMaxRange(issue.range) <= attributedText.length else { return }
        let mutable = NSMutableAttributedString(attributedString: attributedText)
        let attributes = mutable.attributes(at: issue.range.location, effectiveRange: nil)
        mutable.replaceCharacters(
            in: issue.range,
            with: NSAttributedString(string: replacement, attributes: attributes)
        )
        replaceContent(with: mutable)
        spellingManager.didReplaceCurrentIssue(with: replacement)
    }

    private func handleImageImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            insertImage(try Data(contentsOf: url))
        } catch {
            presentImageImportError(error)
        }
    }

    private func insertImage(_ data: Data) {
        guard let attachment = ImageAttachment.from(imageData: data) else {
            presentImageImportError(CocoaError(.fileReadCorruptFile))
            return
        }
        let currentContent = textViewCoordinator.textView?.attributedText ?? attributedText
        let mutable = NSMutableAttributedString(attributedString: currentContent)
        let safeLocation = min(
            max(pendingImageInsertionLocation ?? selectedRange.location, 0),
            mutable.length
        )
        let insertion = NSMutableAttributedString(attachment: attachment)
        insertion.append(NSAttributedString(string: "\n"))
        mutable.insert(insertion, at: safeLocation)
        pendingImageInsertionLocation = nil
        selectedRange = NSRange(location: safeLocation + insertion.length, length: 0)
        selectedImage = attachment
        replaceContent(with: mutable)
    }

    private func updateImage(_ attachment: ImageAttachment, with values: ImageStyleEditorValues) {
        let sourceContent = textViewCoordinator.textView?.attributedText ?? attributedText
        let mutable = NSMutableAttributedString(attributedString: sourceContent)
        var attachmentRange: NSRange?
        mutable.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: mutable.length)
        ) { value, range, stop in
            guard let candidate = value as? ImageAttachment,
                  candidate.imageID == attachment.imageID else { return }
            attachmentRange = range
            stop.pointee = true
        }
        guard let attachmentRange,
              let imageData = values.imageData ?? attachment.imageData ?? attachment.image?.pngData(),
              let updatedAttachment = ImageAttachment.from(
                imageData: imageData,
                scale: values.scale,
                alignment: values.alignment
              ) else {
            return
        }

        updatedAttachment.imageID = attachment.imageID
        updatedAttachment.originalFilename = attachment.originalFilename
        updatedAttachment.fileID = attachment.fileID
        updatedAttachment.imageStyleName = values.imageStyleName
        updatedAttachment.spacingAbove = max(0, values.spacingAbove)
        updatedAttachment.spacingBelow = max(0, values.spacingBelow)
        updatedAttachment.borderStyle = values.borderStyle
        updatedAttachment.borderPadding = max(0, values.borderPadding)
        updatedAttachment.updateCaption(
            hasCaption: values.hasCaption,
            prefix: values.captionPrefix,
            text: values.captionText,
            style: values.captionStyle
        )

        mutable.replaceCharacters(
            in: attachmentRange,
            with: NSAttributedString(attachment: updatedAttachment)
        )
        mutable.addAttribute(
            .paragraphStyle,
            value: updatedAttachment.paragraphStyle(),
            range: attachmentRange
        )
        selectedImage = updatedAttachment
        selectedRange = attachmentRange
        replaceContent(with: mutable)
    }

    private func deleteImage(_ attachment: ImageAttachment, at position: Int) {
        let sourceContent = textViewCoordinator.textView?.attributedText ?? attributedText
        guard position >= 0,
              position < sourceContent.length,
              let storedAttachment = sourceContent.attribute(
                .attachment,
                at: position,
                effectiveRange: nil
              ) as? ImageAttachment,
              storedAttachment.imageID == attachment.imageID else {
            return
        }

        let mutable = NSMutableAttributedString(attributedString: sourceContent)
        mutable.deleteCharacters(in: NSRange(location: position, length: 1))
        selectedImage = nil
        selectedRange = NSRange(location: position, length: 0)
        textViewCoordinator.textView?.clearImageSelectionOverlay()
        textViewCoordinator.textView?.tintColor = .label
        replaceContent(with: mutable)
    }

    private func presentImageImportError(_ error: Error) {
        imageImportError = error.localizedDescription
        showImageImportError = true
    }

    private func deleteEntry() {
        guard canEdit else { return }
        entry.isTrashed = true
        entry.deletedDate = Date()
        entry.modifiedDate = Date()
        entry.journal?.modifiedDate = Date()
        WriteCoalescer.shared.requestSave(reason: "trash-journal-entry")
        dismiss()
    }

    private func setZoom(_ scale: CGFloat) {
        editorZoomScale = min(max(scale, 0.5), 2)
    }

    private func styleValueIsNonZero(_ value: Any?) -> Bool {
        if let number = value as? NSNumber {
            return number.intValue != 0
        }
        if let value = value as? Int {
            return value != 0
        }
        return false
    }
}

private struct ChangeJournalEntryDateSheet: View {
    @Bindable var entry: JournalEntry
    let onDismiss: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker(
                NSLocalizedString("journal.entryDate", comment: "Journal entry date"),
                selection: Binding(
                    get: { entry.effectiveDate },
                    set: {
                        let calendar = Calendar.current
                        let day = calendar.dateComponents([.year, .month, .day], from: $0)
                        let time = calendar.dateComponents([.hour, .minute, .second], from: entry.displayDate)
                        entry.entryDate = calendar.date(
                            from: DateComponents(
                                year: day.year,
                                month: day.month,
                                day: day.day,
                                hour: time.hour,
                                minute: time.minute,
                                second: time.second
                            )
                        ) ?? $0
                        entry.modifiedDate = Date()
                        WriteCoalescer.shared.requestSave(reason: "journal-entry-date")
                    }
                ),
                in: entry.journal?.dateRange() ?? Date.distantPast...Date.distantFuture,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .padding()
            .navigationTitle(NSLocalizedString("journal.changeDate", comment: "Change journal entry date"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("common.done", comment: "Done")) {
                        closeSheet()
                    }
                }
            }
        }
    }

    private func closeSheet() {
        onDismiss()
        dismiss()
        dismissPresentedSheetOnCatalyst()
    }
}
