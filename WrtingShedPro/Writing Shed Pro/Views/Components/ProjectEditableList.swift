import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum WritingSectionDisclosureState {
    private static let storageKey = "writingSectionCollapsedIDs"

    static func restore(defaults: UserDefaults = .standard) -> Set<UUID> {
        Set(
            defaults.stringArray(forKey: storageKey)?
                .compactMap(UUID.init(uuidString:)) ?? []
        )
    }

    static func save(_ collapsedSectionIDs: Set<UUID>, defaults: UserDefaults = .standard) {
        defaults.set(
            collapsedSectionIDs.map(\.uuidString).sorted(),
            forKey: storageKey
        )
    }
}

/// A specialized EditableList for Project items
struct ProjectEditableList: View {
    private enum ProjectExportTarget {
        case share
        case saveAs
    }

    private enum WritingListItem: Identifiable {
        case project(Project)
        case journal(Journal)

        var id: String {
            switch self {
            case .project(let project):
                return "project-\(project.id.uuidString)"
            case .journal(let journal):
                return "journal-\(journal.id.uuidString)"
            }
        }

        var name: String {
            switch self {
            case .project(let project):
                return project.name ?? ""
            case .journal(let journal):
                return journal.name
            }
        }

        var creationDate: Date {
            switch self {
            case .project(let project):
                return project.creationDate ?? .distantPast
            case .journal(let journal):
                return journal.creationDate
            }
        }

        var modifiedDate: Date {
            switch self {
            case .project(let project):
                return project.modifiedDate ?? .distantPast
            case .journal(let journal):
                return journal.modifiedDate
            }
        }

        var userOrder: Int? {
            switch self {
            case .project(let project):
                return project.userOrder
            case .journal(let journal):
                return journal.userOrder
            }
        }

        var sectionID: UUID? {
            switch self {
            case .project(let project):
                return project.writingListSection?.id
            case .journal(let journal):
                return journal.writingListSection?.id
            }
        }

        func assign(to section: WritingListSection?, order: Int, modifiedAt: Date) {
            switch self {
            case .project(let project):
                project.writingListSection = section
                project.userOrder = order
                project.modifiedDate = modifiedAt
            case .journal(let journal):
                journal.writingListSection = section
                journal.userOrder = order
                journal.modifiedDate = modifiedAt
            }
        }
    }

    private enum SectionedWritingRow: Identifiable {
        case section(WritingListSection)
        case unassigned
        case item(WritingListItem)

        var id: String {
            switch self {
            case .section(let section):
                return "section-\(section.id.uuidString)"
            case .unassigned:
                return "section-unassigned"
            case .item(let item):
                return item.id
            }
        }
    }

    private enum JournalSheet: Identifiable {
        case details(Journal)
        case pageSetup(Journal)
        case export(Journal)
        case search(Journal)
        case spelling(Journal)

        var id: String {
            switch self {
            case .details(let journal):
                return "details-\(journal.id.uuidString)"
            case .pageSetup(let journal):
                return "page-setup-\(journal.id.uuidString)"
            case .export(let journal):
                return "export-\(journal.id.uuidString)"
            case .search(let journal):
                return "search-\(journal.id.uuidString)"
            case .spelling(let journal):
                return "spelling-\(journal.id.uuidString)"
            }
        }
    }

    private struct JournalWritingItemView: View {
        @Bindable var journal: Journal
        let onShowDetails: () -> Void
        let onPageSetup: () -> Void
        let onSearch: () -> Void
        let onCheckSpelling: () -> Void
        let onExport: () -> Void
        let writingSections: [WritingListSection]
        let onMoveToWritingSection: (WritingListSection?) -> Void
        @Query(sort: \StyleSheet.name) private var allStyleSheets: [StyleSheet]
        @State private var upgradePromptReason: UpgradePromptReason?

        private var styleSheets: [StyleSheet] {
            StyleSheetService.uniqueStyleSheets(
                from: allStyleSheets,
                preferredSheetID: journal.styleSheetID
            )
        }

        var body: some View {
            HStack {
                NavigationLink(value: journal) {
                    HStack {
                    Image(systemName: "book.closed.fill")
                        .imageScale(.large)
                        .foregroundStyle(.teal)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(journal.name)
                            .font(.headline)
                        Text(
                            String(
                                format: NSLocalizedString("journal.typeNameWithYear", comment: "Journal writing type and year"),
                                journal.resolvedYear()
                            )
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                    }
                    .contentShape(Rectangle())
                }
                journalOptionsMenu
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Writing: \(journal.name)")
            .accessibilityValue(
                String(
                    format: NSLocalizedString("journal.typeNameWithYear", comment: "Journal writing type and year"),
                    journal.resolvedYear()
                )
            )
        }

        private var journalOptionsMenu: some View {
            Menu {
                Button(action: onShowDetails) {
                    Label(
                        NSLocalizedString("journal.showDetails", comment: "Show Journal details"),
                        systemImage: "info.circle"
                    )
                }
                Button {
                    if EntitlementManager.shared.canModifyJournal() {
                        onPageSetup()
                    } else {
                        upgradePromptReason = .journalLimit
                    }
                } label: {
                    Label(
                        NSLocalizedString("projectItem.pageSetup", comment: "Page setup"),
                        systemImage: "doc.richtext"
                    )
                }
                Button(action: onSearch) {
                    Label(
                        NSLocalizedString("journal.search.all", comment: "Search and replace in Journal"),
                        systemImage: "magnifyingglass"
                    )
                }
                Button(action: onCheckSpelling) {
                    Label(
                        NSLocalizedString("journal.spelling.all", comment: "Check Journal spelling"),
                        systemImage: "text.badge.checkmark"
                    )
                }
                if !writingSections.isEmpty {
                    Menu {
                        ForEach(writingSections) { section in
                            Button {
                                onMoveToWritingSection(section)
                            } label: {
                                HStack {
                                    Text(section.name)
                                    if journal.writingListSection?.id == section.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                        Divider()
                        Button {
                            onMoveToWritingSection(nil)
                        } label: {
                            HStack {
                                Text(NSLocalizedString("writingSections.unassigned", comment: "Unassigned"))
                                if journal.writingListSection == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    } label: {
                        Label(
                            NSLocalizedString("writingSections.moveToSection", comment: "Move Writing to section"),
                            systemImage: "folder"
                        )
                    }
                }
                Menu {
                    ForEach(styleSheets, id: \.id) { styleSheet in
                        Button {
                            guard EntitlementManager.shared.canModifyJournal() else {
                                upgradePromptReason = .journalLimit
                                return
                            }
                            journal.styleSheetID = styleSheet.id
                            journal.modifiedDate = Date()
                            WriteCoalescer.shared.requestSave(reason: "journal-select-stylesheet")
                        } label: {
                            HStack {
                                Text(styleSheet.name)
                                if styleSheet.isSystemStyleSheet {
                                    Image(systemName: "star.fill")
                                }
                                if journal.styleSheetID == styleSheet.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        NSLocalizedString("journal.selectStylesheet", comment: "Select Journal stylesheet"),
                        systemImage: "textformat"
                    )
                }
                Button(action: onExport) {
                    Label(
                        NSLocalizedString("journal.export", comment: "Export Journal"),
                        systemImage: "arrow.up.doc"
                    )
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.large)
                    .foregroundStyle(.blue)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                NSLocalizedString("journal.options", comment: "Journal options menu")
            )
            .upgradePrompt(reason: $upgradePromptReason)
        }
    }

    private struct JournalDetailsSheet: View {
        @Bindable var journal: Journal
        let onDismiss: () -> Void
        @Environment(\.dismiss) private var dismiss
        @State private var author = ""
        @State private var upgradePromptReason: UpgradePromptReason?

        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        LabeledContent(
                            NSLocalizedString("addProject.projectName", comment: "Writing name"),
                            value: journal.name
                        )
                        LabeledContent(
                            NSLocalizedString("journal.year", comment: "Journal year"),
                            value: journal.resolvedYear().formatted(.number.grouping(.never))
                        )
                        LabeledContent {
                            if EntitlementManager.shared.canModifyJournal() {
                                TextField(
                                    NSLocalizedString("projectDetail.author.placeholder", comment: "Author name"),
                                    text: $author
                                )
                                .multilineTextAlignment(.trailing)
                                .onChange(of: author) { _, value in
                                    journal.author = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? nil
                                        : value
                                    journal.modifiedDate = Date()
                                    WriteCoalescer.shared.requestSave(reason: "journal-author-change")
                                }
                            } else {
                                Button {
                                    upgradePromptReason = .journalLimit
                                } label: {
                                    Text(
                                        author.isEmpty
                                            ? NSLocalizedString("projectDetail.author.placeholder", comment: "Author name")
                                            : author
                                    )
                                }
                            }
                        } label: {
                            Text(NSLocalizedString("projectDetail.author", comment: "Journal author"))
                        }
                        LabeledContent(
                            NSLocalizedString("journal.details.entries", comment: "Journal entry count"),
                            value: journal.activeEntries(inYear: journal.resolvedYear()).count.formatted()
                        )
                        LabeledContent(
                            NSLocalizedString("journal.details.created", comment: "Journal creation date"),
                            value: journal.creationDate.formatted(date: .long, time: .shortened)
                        )
                        LabeledContent(
                            NSLocalizedString("journal.details.modified", comment: "Journal modification date"),
                            value: journal.modifiedDate.formatted(date: .long, time: .shortened)
                        )
                    }
                }
                .navigationTitle(
                    NSLocalizedString("journal.details.title", comment: "Journal details title")
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(NSLocalizedString("common.done", comment: "Done")) {
                            closeSheet()
                        }
                    }
                }
                .onAppear {
                    author = journal.author ?? ""
                }
                .upgradePrompt(reason: $upgradePromptReason)
            }
        }

        private func closeSheet() {
            onDismiss()
            dismiss()
            dismissPresentedSheetOnCatalyst()
        }

    }

    @Environment(\.modelContext) private var modelContext
    let projects: [Project]
    let journals: [Journal]
    @Binding var selectedSortOrder: SortOrder
    @Binding var isEditMode: Bool
    let onOpenProject: (Project) -> Void
    @State private var selectedProjectForInfo: Project?
    @State private var selectedProjectForPublicationHistory: Project?
    @State private var selectedProjectForPageSetup: Project?
    @State private var selectedBlankProjectForConversion: Project?
    @State private var showingManageForms = false
    @State private var showingPoetrySettings = false
    @State private var showDeleteConfirmation = false
    @State private var projectsToDelete: IndexSet?
    @State private var deleteInfo: (count: Int, firstName: String)?
    @State private var showJournalDeleteConfirmation = false
    @State private var journalsToDelete: IndexSet?
    @State private var journalDeleteInfo: (count: Int, firstName: String)?
    
    // Export state
    @State private var projectToExport: Project?
    @State private var projectForExportOptions: Project?
    @State private var exportData: Data?
    @State private var exportFilename: String = ""
    @State private var showExportSaveDialog = false
    @State private var shareableFileURL: URL?
    @State private var showShareSheet = false
    @State private var showExportError = false
    @State private var exportErrorMessage = ""
    @State private var showDeleteError = false
    @State private var deleteErrorMessage = ""
    @State private var isWaitingForPermanentDelete = false
    @State private var upgradePromptReason: UpgradePromptReason?
    @State private var journalSheet: JournalSheet?
    @State private var lastSeenNameByProjectID: [UUID: String] = [:]
    @State private var collapsedWritingSectionIDs: Set<UUID> = []
    @State private var showSectionNamePrompt = false
    @State private var sectionName = ""
    @State private var sectionBeingRenamed: WritingListSection?
    @State private var sectionToDelete: WritingListSection?
    @State private var showSectionNameError = false
    @Query private var allProjects: [Project]
    @Query private var writingSections: [WritingListSection]
    
    // Sort and display state
    private var sortedProjects: [Project] {
        ProjectSortService.sortProjects(projects, by: selectedSortOrder)
    }

    private var sortedJournals: [Journal] {
        switch selectedSortOrder {
        case .byName:
            return journals.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .byCreationDate, .byUserOrder:
            return journals.sorted { $0.creationDate < $1.creationDate }
        case .byModifiedDate:
            return journals.sorted { $0.modifiedDate > $1.modifiedDate }
        }
    }

    private var sortedWritingItems: [WritingListItem] {
        let items = projects.map(WritingListItem.project) + journals.map(WritingListItem.journal)
        return items.sorted { lhs, rhs in
            switch selectedSortOrder {
            case .byName:
                let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
            case .byCreationDate:
                return lhs.creationDate == rhs.creationDate ? lhs.id < rhs.id : lhs.creationDate < rhs.creationDate
            case .byModifiedDate:
                return lhs.modifiedDate == rhs.modifiedDate ? lhs.id < rhs.id : lhs.modifiedDate > rhs.modifiedDate
            case .byUserOrder:
                let lhsOrder = lhs.userOrder ?? Int.max
                let rhsOrder = rhs.userOrder ?? Int.max
                if lhsOrder != rhsOrder {
                    return lhsOrder < rhsOrder
                }
                if lhs.creationDate != rhs.creationDate {
                    return lhs.creationDate < rhs.creationDate
                }
                let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
            }
        }
    }

    private var manuallySortedWritingItems: [WritingListItem] {
        let items = projects.map(WritingListItem.project) + journals.map(WritingListItem.journal)
        return items.sorted { lhs, rhs in
            let lhsOrder = lhs.userOrder ?? Int.max
            let rhsOrder = rhs.userOrder ?? Int.max
            if lhsOrder != rhsOrder {
                return lhsOrder < rhsOrder
            }
            if lhs.creationDate != rhs.creationDate {
                return lhs.creationDate < rhs.creationDate
            }
            let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    private var sortedWritingSections: [WritingListSection] {
        writingSections.sorted {
            if $0.userOrder != $1.userOrder {
                return $0.userOrder < $1.userOrder
            }
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame
                ? $0.id.uuidString < $1.id.uuidString
                : comparison == .orderedAscending
        }
    }

    private var unassignedWritingItems: [WritingListItem] {
        manuallySortedWritingItems.filter { $0.sectionID == nil }
    }

    private var sectionedWritingRows: [SectionedWritingRow] {
        var rows: [SectionedWritingRow] = []
        for section in sortedWritingSections {
            rows.append(.section(section))
            if !collapsedWritingSectionIDs.contains(section.id) {
                rows.append(contentsOf: writingItems(in: section).map { .item($0) })
            }
        }
        rows.append(.unassigned)
        if !collapsedWritingSectionIDs.contains(unassignedSectionID) {
            rows.append(contentsOf: unassignedWritingItems.map { .item($0) })
        }
        return rows
    }

    private var canManageWritingSections: Bool {
        EntitlementManager.shared.canModifyContent
            || EntitlementManager.shared.canModifyJournal()
            || projects.contains(where: { $0.type == .blank })
    }

    private var projectInventorySignature: String {
        sortedProjects.map { "\($0.id.uuidString):\($0.name ?? "")" }.joined(separator: "|")
    }

    private var duplicateIDs: Set<UUID> {
        DeduplicationService.duplicateProjectIDs(in: projects)
    }

    var body: some View {
        projectListView
            .navigationDestination(for: Project.self) { project in
                ProjectDetailView(project: project)
            }
            .navigationDestination(item: $selectedProjectForPublicationHistory) { project in
                PublicationHistoryView(project: project)
            }
            .onChange(of: projects.isEmpty && journals.isEmpty) { _, isEmpty in
                if isEmpty && isEditMode {
                    withAnimation {
                        isEditMode = false
                    }
                }
            }
            .onAppear {
                collapsedWritingSectionIDs = WritingSectionDisclosureState.restore()
                trackProjectNameTransitions(reason: "onAppear")
                logProjectInventory(reason: "onAppear")
            }
            .onChange(of: projectInventorySignature) { _, _ in
                trackProjectNameTransitions(reason: "inventoryChanged")
                logProjectInventory(reason: "inventoryChanged")
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        beginCreatingSection()
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                    .accessibilityLabel(
                        NSLocalizedString("writingSections.add", comment: "Add Writing section")
                    )
                    .disabled(isEditMode || !canManageWritingSections)
                }
            }
            .sheet(item: $selectedProjectForInfo) { project in
                projectInfoSheet(project)
            }
            .sheet(item: $selectedProjectForPageSetup) { project in
                PageSetupForm(project: project)
            }
            .sheet(item: $selectedBlankProjectForConversion) { project in
                BlankWritingConversionSheet(project: project)
            }
            .sheet(isPresented: $showingManageForms) {
                PoetryFormManagementView()
            }
            .sheet(isPresented: $showingPoetrySettings) {
                PoetrySettingsSheet()
            }
            .sheet(item: $journalSheet) { sheet in
                switch sheet {
                case .details(let journal):
                    JournalDetailsSheet(
                        journal: journal,
                        onDismiss: { journalSheet = nil }
                    )
                case .pageSetup(let journal):
                    PageSetupForm(journal: journal)
                case .export(let journal):
                    JournalView.JournalExportSheet(journal: journal)
                case .search(let journal):
                    JournalSearchView(journal: journal)
                case .spelling(let journal):
                    JournalSpellingView(journal: journal)
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let fileURL = shareableFileURL {
                    ShareSheet(urls: [fileURL])
                }
            }
            .fileExporter(
                isPresented: $showExportSaveDialog,
                document: exportData.map { ProjectExportDocument(data: $0) },
                contentType: UTType("com.writing-shed.wsp") ?? .json,
                defaultFilename: exportFilename,
                onCompletion: handleSaveAsResult
            )
            .alert("Export Error", isPresented: $showExportError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(exportErrorMessage)
            }
            .alert(NSLocalizedString("project.deleteForever.saveFailed.title", comment: "Delete failed"), isPresented: $showDeleteError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(deleteErrorMessage)
            }
            .alert(
                sectionBeingRenamed == nil
                    ? NSLocalizedString("writingSections.add.title", comment: "New section")
                    : NSLocalizedString("writingSections.rename.title", comment: "Rename section"),
                isPresented: $showSectionNamePrompt
            ) {
                TextField(
                    NSLocalizedString("writingSections.name.placeholder", comment: "Section name"),
                    text: $sectionName
                )
                Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {
                    clearSectionNamePrompt()
                }
                Button(
                    sectionBeingRenamed == nil
                        ? NSLocalizedString("button.add", comment: "Add")
                        : NSLocalizedString("button.save", comment: "Save")
                ) {
                    saveSectionName()
                }
                .disabled(sectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert(
                NSLocalizedString("writingSections.name.error.title", comment: "Section name unavailable"),
                isPresented: $showSectionNameError
            ) {
                Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) { }
            } message: {
                Text(NSLocalizedString("writingSections.name.error.message", comment: "Section names must be unique"))
            }
            .alert(
                NSLocalizedString("writingSections.delete.title", comment: "Delete section?"),
                isPresented: Binding(
                    get: { sectionToDelete != nil },
                    set: { if !$0 { sectionToDelete = nil } }
                ),
                presenting: sectionToDelete
            ) { section in
                Button(NSLocalizedString("button.delete", comment: "Delete"), role: .destructive) {
                    deleteWritingSection(section)
                }
                Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {
                    sectionToDelete = nil
                }
            } message: { section in
                Text(
                    String(
                        format: NSLocalizedString("writingSections.delete.message", comment: "Delete section and unassign its contents"),
                        section.name
                    )
                )
            }
            .upgradePrompt(reason: $upgradePromptReason) {
                // User can retry the original action after upgrading.
            }
            .confirmationDialog(
                NSLocalizedString("projectItem.exportProject", comment: "Export project"),
                isPresented: Binding(
                    get: { projectForExportOptions != nil },
                    set: { if !$0 { projectForExportOptions = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(NSLocalizedString("manuscript.share", comment: "Share")) {
                    guard let project = projectForExportOptions else { return }
                    projectForExportOptions = nil
                    exportProject(project)
                }
                Button(NSLocalizedString("manuscript.saveAs", comment: "Save As…")) {
                    guard let project = projectForExportOptions else { return }
                    projectForExportOptions = nil
                    saveAsProject(project)
                }
                Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {
                    projectForExportOptions = nil
                }
            }
            .confirmationDialog(
                Text(NSLocalizedString("projectEditableList.deleteTitle", comment: "Delete project(s) confirmation dialog title")),
                isPresented: $showDeleteConfirmation,
                presenting: deleteInfo,
                actions: { _ in
                    Button(NSLocalizedString("projectEditableList.delete", comment: "Delete button"), role: .destructive) {
                        moveProjectsToTrash()
                    }
                    Button(NSLocalizedString("projectEditableList.deleteForever", comment: "Delete Forever button"), role: .destructive) {
                        Task {
                            await deleteProjectsPermanently()
                        }
                    }
                    Button(NSLocalizedString("button.cancel", comment: "Cancel button"), role: .cancel) {
                        projectsToDelete = nil
                        deleteInfo = nil
                    }
                },
                message: { _ in
                    Text(NSLocalizedString("projectEditableList.deleteMessage", comment: "Delete projects message"))
                }
            )
            .confirmationDialog(
                Text(NSLocalizedString("projectEditableList.deleteTitle", comment: "Delete Writing confirmation")),
                isPresented: $showJournalDeleteConfirmation,
                presenting: journalDeleteInfo,
                actions: { _ in
                    Button(NSLocalizedString("projectEditableList.delete", comment: "Move to trash"), role: .destructive) {
                        moveJournalsToTrash()
                    }
                    Button(NSLocalizedString("projectEditableList.deleteForever", comment: "Delete forever"), role: .destructive) {
                        Task {
                            await deleteJournalsPermanently()
                        }
                    }
                    Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {
                        journalsToDelete = nil
                        journalDeleteInfo = nil
                    }
                },
                message: { _ in
                    Text(NSLocalizedString("projectEditableList.deleteMessage", comment: "Delete Writing message"))
                }
            )
    }

    private var projectListView: some View {
        List {
            if sortedWritingSections.isEmpty {
                writingRows(sortedWritingItems, in: nil, usesSections: false)
            } else {
                sectionedWritingRowsView
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(isEditMode ? .active : .inactive))
    }

    private var unassignedSectionID: UUID {
        UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    }

    private func writingItems(in section: WritingListSection) -> [WritingListItem] {
        manuallySortedWritingItems.filter { $0.sectionID == section.id }
    }

    @ViewBuilder
    private func writingRows(
        _ items: [WritingListItem],
        in section: WritingListSection?,
        usesSections: Bool
    ) -> some View {
        ForEach(items) { item in
            writingRow(item)
        }
        .onDelete { offsets in
            deleteWritings(at: offsets, in: items)
        }
        .onMove { offsets, destination in
            if usesSections {
                moveWritings(in: section, items: items, from: offsets, to: destination)
            } else {
                moveWritings(from: offsets, to: destination)
            }
        }
    }

    @ViewBuilder
    private var sectionedWritingRowsView: some View {
        ForEach(sectionedWritingRows) { row in
            switch row {
            case .section(let section):
                writingSectionHeader(section)
                    .deleteDisabled(true)
                    .moveDisabled(true)
                    .listRowBackground(Color(uiColor: .secondarySystemBackground))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 12))
            case .unassigned:
                unassignedSectionHeader
                    .deleteDisabled(true)
                    .moveDisabled(true)
                    .listRowBackground(Color(uiColor: .secondarySystemBackground))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 12))
            case .item(let item):
                writingRow(item)
            }
        }
        .onDelete(perform: deleteSectionedWritingRows)
        .onMove(perform: moveSectionedWritingRows)
    }

    @ViewBuilder
    private func writingRow(_ item: WritingListItem) -> some View {
        switch item {
        case .project(let project):
            projectRow(project)
        case .journal(let journal):
            JournalWritingItemView(
                journal: journal,
                onShowDetails: { journalSheet = .details(journal) },
                onPageSetup: { journalSheet = .pageSetup(journal) },
                onSearch: { journalSheet = .search(journal) },
                onCheckSpelling: { journalSheet = .spelling(journal) },
                onExport: { journalSheet = .export(journal) },
                writingSections: sortedWritingSections,
                onMoveToWritingSection: { section in
                    _ = moveWriting(
                        draggedID: WritingListItem.journal(journal).id,
                        to: section,
                        before: nil
                    )
                }
            )
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        }
    }

    private func writingSectionHeader(_ section: WritingListSection) -> some View {
        HStack(spacing: 8) {
            Button {
                toggleWritingSection(section.id)
            } label: {
                Label {
                    Text(section.name)
                        .font(.headline)
                } icon: {
                    Image(
                        systemName: collapsedWritingSectionIDs.contains(section.id)
                            ? "chevron.right"
                            : "chevron.down"
                    )
                }
            }
            .buttonStyle(.plain)

            Text(writingItems(in: section).count.formatted())
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Menu {
                Button {
                    beginRenamingSection(section)
                } label: {
                    Label(
                        NSLocalizedString("writingSections.rename", comment: "Rename section"),
                        systemImage: "pencil"
                    )
                }
                Button {
                    moveWritingSection(section, offset: -1)
                } label: {
                    Label(
                        NSLocalizedString("writingSections.moveUp", comment: "Move section up"),
                        systemImage: "arrow.up"
                    )
                }
                .disabled(sortedWritingSections.first?.id == section.id)
                Button {
                    moveWritingSection(section, offset: 1)
                } label: {
                    Label(
                        NSLocalizedString("writingSections.moveDown", comment: "Move section down"),
                        systemImage: "arrow.down"
                    )
                }
                .disabled(sortedWritingSections.last?.id == section.id)
                Divider()
                Button(role: .destructive) {
                    sectionToDelete = section
                } label: {
                    Label(
                        NSLocalizedString("writingSections.delete", comment: "Delete section"),
                        systemImage: "trash"
                    )
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .disabled(!canManageWritingSections)
            .accessibilityLabel(
                String(
                    format: NSLocalizedString("writingSections.options", comment: "Section options"),
                    section.name
                )
            )
        }
        .contentShape(Rectangle())
    }

    private var unassignedSectionHeader: some View {
        HStack(spacing: 8) {
            Button {
                toggleWritingSection(unassignedSectionID)
            } label: {
                Label {
                    Text(NSLocalizedString("writingSections.unassigned", comment: "Unassigned Writings"))
                        .font(.headline)
                } icon: {
                    Image(
                        systemName: collapsedWritingSectionIDs.contains(unassignedSectionID)
                            ? "chevron.right"
                            : "chevron.down"
                    )
                }
            }
            .buttonStyle(.plain)

            Text(unassignedWritingItems.count.formatted())
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func projectRow(_ project: Project) -> some View {
        ProjectItemView(
            project: project,
            onOpenTapped: {
                onOpenProject(project)
            },
            onInfoTapped: {
                selectedProjectForInfo = project
            },
            onPublicationHistoryTapped: {
                selectedProjectForPublicationHistory = project
            },
            onPageSetupTapped: {
                selectedProjectForPageSetup = project
            },
            onManageFormsTapped: project.type == .poetry ? {
                showingManageForms = true
            } : nil,
            onPoetrySettingsTapped: (project.type == .poetry || (project.type == .fiction && project.fictionClass == .verseNovel)) ? {
                showingPoetrySettings = true
            } : nil,
            onConvertBlankTapped: project.type == .blank ? {
                selectedBlankProjectForConversion = project
            } : nil,
            onDuplicateTapped: {
                duplicateProject(project)
            },
            onExportTapped: {
                projectForExportOptions = project
            },
            writingSections: sortedWritingSections,
            onMoveToWritingSection: { section in
                _ = moveWriting(
                    draggedID: WritingListItem.project(project).id,
                    to: section,
                    before: nil
                )
            },
            isDuplicate: duplicateIDs.contains(project.id)
        )
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    private func projectInfoSheet(_ project: Project) -> some View {
        ProjectInfoSheet(
            project: project,
            isPresented: Binding(
                get: { selectedProjectForInfo != nil },
                set: { if !$0 { selectedProjectForInfo = nil } }
            ),
            showDeleteConfirmation: .constant(false),
            errorMessage: .constant(""),
            showErrorAlert: .constant(false)
        )
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func handleSaveAsResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            #if DEBUG
            print("[ProjectExport] ✅ Saved to: \(url.path)")
            #endif
        case .failure(let error):
            #if DEBUG
            print("[ProjectExport] ❌ Save failed: \(error)")
            #endif
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }
        exportData = nil
        projectToExport = nil
    }

    private func shareExportedProject(data: Data, filename: String) {
        if let fileURL = ShareService.shared.createShareableFile(
            data: data,
            filename: filename,
            contentType: UTType("com.writing-shed.wsp") ?? .json
        ) {
            shareableFileURL = fileURL
            showShareSheet = true
        } else {
            exportErrorMessage = NSLocalizedString("export.error.failed", comment: "Export failed")
            showExportError = true
        }
    }
    
    // MARK: - Export
    
    private func exportProject(_ project: Project) {
        if !EntitlementManager.shared.canExport(projectType: project.type) {
            upgradePromptReason = .exportBlocked(projectType: project.type)
            return
        }

        do {
            let exportService = JSONExportService()
            let data = try exportService.exportProject(project)
            
            // Default project export action is Share
            exportFilename = "\(project.name ?? "Untitled").wsp"
            projectToExport = project
            exportData = data
            shareExportedProject(data: data, filename: exportFilename)
            
            #if DEBUG
            print("[ProjectExport] Prepared export for: \(project.name ?? "Untitled") (\(data.count) bytes)")
            #endif
        } catch {
            #if DEBUG
            print("[ProjectExport] ❌ Export preparation failed: \(error)")
            #endif
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }
    }

    private func saveAsProject(_ project: Project) {
        if !EntitlementManager.shared.canExport(projectType: project.type) {
            upgradePromptReason = .exportBlocked(projectType: project.type)
            return
        }

        do {
            let exportService = JSONExportService()
            let data = try exportService.exportProject(project)

            exportFilename = "\(project.name ?? "Untitled").wsp"
            projectToExport = project
            exportData = data
            showExportSaveDialog = true
        } catch {
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }
    }

    private func duplicateProject(_ project: Project) {
        let existingProjectsOfType = ProjectGateCounterService.activeProjectCount(
            ofType: project.type,
            in: allProjects
        )
        if !EntitlementManager.shared.canCreateProject(ofType: project.type, existingCount: existingProjectsOfType) {
            upgradePromptReason = .projectLimit(projectType: project.type)
            return
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("project-duplicate-\(UUID().uuidString)")
            .appendingPathExtension("wsp")

        do {
            let exportService = JSONExportService()
            let data = try exportService.exportProject(project)
            try data.write(to: tempURL, options: .atomic)

            let errorHandler = ImportErrorHandler()
            DeduplicationService.pauseZombieDeletion(for: 45)
            let importContext = ModelContext(modelContext.container)
            importContext.autosaveEnabled = false
            let importService = JSONImportService(
                modelContext: importContext,
                errorHandler: errorHandler,
                generateNewUUIDs: true
            )

            _ = try importService.importFromJSON(fileURL: tempURL)
            WriteCoalescer.shared?.requestSave(reason: "project-duplicate-import")
            WriteCoalescer.shared?.flush()
        } catch {
            exportErrorMessage = error.localizedDescription
            showExportError = true
        }

        try? FileManager.default.removeItem(at: tempURL)
    }
    
    // MARK: - Delete

    private func deleteWritings(
        at offsets: IndexSet,
        in displayedItems: [WritingListItem]? = nil
    ) {
        let sourceItems = displayedItems ?? sortedWritingItems
        let selected = offsets.compactMap {
            $0 < sourceItems.count ? sourceItems[$0] : nil
        }
        let selectedProjects = selected.compactMap { item -> Project? in
            guard case .project(let project) = item else { return nil }
            return project
        }
        let selectedJournals = selected.compactMap { item -> Journal? in
            guard case .journal(let journal) = item else { return nil }
            return journal
        }

        if !selectedProjects.isEmpty && selectedJournals.isEmpty {
            let projectIDs = Set(selectedProjects.map(\.id))
            deleteProjects(at: IndexSet(sortedProjects.indices.filter { projectIDs.contains(sortedProjects[$0].id) }))
        } else if !selectedJournals.isEmpty && selectedProjects.isEmpty {
            let journalIDs = Set(selectedJournals.map(\.id))
            deleteJournals(at: IndexSet(sortedJournals.indices.filter { journalIDs.contains(sortedJournals[$0].id) }))
        }
    }
    
    private func deleteProjects(at offsets: IndexSet) {
        // Safely capture project information before showing dialog
        guard let firstIndex = offsets.first, firstIndex < sortedProjects.count else {
            return
        }
        
        projectsToDelete = offsets
        
        // Store count and first project name for the confirmation message
        let firstName = sortedProjects[firstIndex].name ?? "Untitled Project"
        deleteInfo = (count: offsets.count, firstName: firstName)
        
        showDeleteConfirmation = true
    }
    
    private func moveProjectsToTrash() {
        guard let offsets = projectsToDelete else { return }
        guard canPerformProjectDeletion(reason: "project-list-trash") else { return }
        let deletedAt = Date()
        let projects = offsets.compactMap { index in
            index < sortedProjects.count ? sortedProjects[index] : nil
        }

        guard !projects.isEmpty else { return }

        for index in offsets {
            guard index < sortedProjects.count else { continue }
            let project = sortedProjects[index]
            DeduplicationService.trashProjectFamily(project, context: modelContext, deletedAt: deletedAt)
        }
        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "project-list-trash")
        } catch {
            for project in projects {
                DeduplicationService.restoreProjectFamily(project, context: modelContext)
            }
            deleteErrorMessage = String(
                format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed message"),
                error.localizedDescription
            )
            showDeleteError = true
            return
        }
        projectsToDelete = nil
        deleteInfo = nil
        showDeleteConfirmation = false
    }
    
    private func deleteProjectsPermanently() async {
        guard !isWaitingForPermanentDelete else { return }
        guard let offsets = projectsToDelete else { return }
        let selectedProjects = offsets.compactMap {
            $0 < sortedProjects.count ? sortedProjects[$0] : nil
        }
        let canModifySelectedProjects = EntitlementManager.shared.canModifyContent
            || (!selectedProjects.isEmpty && selectedProjects.allSatisfy { $0.type == .blank })
        guard canModifySelectedProjects else {
            let projectType = selectedProjects.first?.type ?? .prose
            upgradePromptReason = .projectLimit(projectType: projectType)
            return
        }

        let reason = "project-editable-list-permanent-delete"
        isWaitingForPermanentDelete = true
        defer { isWaitingForPermanentDelete = false }
        guard await waitForPermanentDeleteWindow(reason: reason) else { return }

        for project in selectedProjects {
            DeduplicationService.permanentlyDeleteProjectFamily(project, context: modelContext)
        }
        do {
            try await flushPermanentDeleteWhenReady(reason: reason)
        } catch {
            deleteErrorMessage = String(
                format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed message"),
                error.localizedDescription
            )
            showDeleteError = true
            return
        }
        projectsToDelete = nil
        deleteInfo = nil
        showDeleteConfirmation = false
    }

    private func deleteJournals(at offsets: IndexSet) {
        guard let firstIndex = offsets.first, firstIndex < sortedJournals.count else { return }
        journalsToDelete = offsets
        journalDeleteInfo = (
            count: offsets.count,
            firstName: sortedJournals[firstIndex].name
        )
        showJournalDeleteConfirmation = true
    }

    private func moveJournalsToTrash() {
        guard EntitlementManager.shared.canModifyJournal(),
              let offsets = journalsToDelete else { return }
        guard canPerformJournalDeletion(reason: "journal-list-trash") else { return }
        let selected = offsets.compactMap {
            $0 < sortedJournals.count ? sortedJournals[$0] : nil
        }
        let deletedAt = Date()
        for journal in selected {
            journal.isTrashed = true
            journal.deletedDate = deletedAt
            journal.modifiedDate = deletedAt
        }
        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "journal-list-trash")
        } catch {
            for journal in selected {
                journal.isTrashed = false
                journal.deletedDate = nil
            }
            deleteErrorMessage = String(
                format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed"),
                error.localizedDescription
            )
            showDeleteError = true
            return
        }
        clearJournalDeletion()
    }

    private func deleteJournalsPermanently() async {
        guard !isWaitingForPermanentDelete else { return }
        guard EntitlementManager.shared.canModifyJournal(),
              let offsets = journalsToDelete else { return }
        let selectedJournals = offsets.compactMap {
            $0 < sortedJournals.count ? sortedJournals[$0] : nil
        }
        let reason = "journal-list-permanent-delete"
        isWaitingForPermanentDelete = true
        defer { isWaitingForPermanentDelete = false }
        guard await waitForPermanentDeleteWindow(reason: reason) else { return }

        for journal in selectedJournals {
            modelContext.delete(journal)
        }
        do {
            try await flushPermanentDeleteWhenReady(reason: reason)
        } catch {
            deleteErrorMessage = String(
                format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed"),
                error.localizedDescription
            )
            showDeleteError = true
            return
        }
        clearJournalDeletion()
    }

    private func waitForPermanentDeleteWindow(reason: String) async -> Bool {
        for _ in 0..<60 {
            if EnsemblesSaveGate.canSaveNow(reason: reason, context: modelContext) {
                return true
            }
            do {
                try await Task.sleep(nanoseconds: 500_000_000)
            } catch {
                return false
            }
        }

        deleteErrorMessage = NSLocalizedString(
            "projectTrash.deleteDeferred.message",
            comment: "Delete deferred while sync finishes"
        )
        showDeleteError = true
        return false
    }

    private func flushPermanentDeleteWhenReady(reason: String) async throws {
        while true {
            do {
                try WriteCoalescer.shared.requestSaveAndFlush(reason: reason)
                return
            } catch is EnsemblesSaveGateError {
                try await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    private func clearJournalDeletion() {
        journalsToDelete = nil
        journalDeleteInfo = nil
        showJournalDeleteConfirmation = false
    }

    private func canPerformJournalDeletion(reason: String) -> Bool {
        guard let ensemblesContainer = Write_App.activeEnsemblesContainer,
              !EnsemblesSaveGate.canSaveNow(reason: reason) else {
            return true
        }

        let error = EnsemblesSaveGateError.syncBusy(
            reason: reason,
            attached: ensemblesContainer.isAttached,
            activity: String(describing: ensemblesContainer.currentActivity)
        )
        deleteErrorMessage = String(
            format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed message"),
            error.localizedDescription
        )
        showDeleteError = true
        return false
    }

    private func canPerformProjectDeletion(reason: String) -> Bool {
        let selectedProjects = projectsToDelete?.compactMap { index in
            index < sortedProjects.count ? sortedProjects[index] : nil
        } ?? []
        let canModifySelectedProjects = EntitlementManager.shared.canModifyContent
            || (!selectedProjects.isEmpty && selectedProjects.allSatisfy { $0.type == .blank })

        if !canModifySelectedProjects {
            let projectType = projectsToDelete?.first.flatMap { index in
                index < sortedProjects.count ? sortedProjects[index].type : nil
            } ?? .prose
            upgradePromptReason = .projectLimit(projectType: projectType)
            return false
        }

        guard let ensemblesContainer = Write_App.activeEnsemblesContainer,
              !EnsemblesSaveGate.canSaveNow(reason: reason) else {
            return true
        }

        let error = EnsemblesSaveGateError.syncBusy(
            reason: reason,
            attached: ensemblesContainer.isAttached,
            activity: String(describing: ensemblesContainer.currentActivity)
        )
        deleteErrorMessage = String(
            format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed message"),
            error.localizedDescription
        )
        showDeleteError = true
        return false
    }

    // MARK: - Writing Sections

    private func beginCreatingSection() {
        sectionBeingRenamed = nil
        sectionName = ""
        showSectionNamePrompt = true
    }

    private func beginRenamingSection(_ section: WritingListSection) {
        sectionBeingRenamed = section
        sectionName = section.name
        showSectionNamePrompt = true
    }

    private func clearSectionNamePrompt() {
        sectionBeingRenamed = nil
        sectionName = ""
    }

    private func saveSectionName() {
        let trimmedName = sectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let renamedSectionID = sectionBeingRenamed?.id
        guard !writingSections.contains(where: {
            $0.id != renamedSectionID
                && $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }) else {
            clearSectionNamePrompt()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                showSectionNameError = true
            }
            return
        }

        if let sectionBeingRenamed {
            sectionBeingRenamed.name = trimmedName
            sectionBeingRenamed.modifiedDate = Date()
        } else {
            let nextOrder = (writingSections.map(\.userOrder).max() ?? -1) + 1
            modelContext.insert(WritingListSection(name: trimmedName, userOrder: nextOrder))
            selectedSortOrder = .byUserOrder
        }

        clearSectionNamePrompt()
        saveWritingOrganization(reason: "writing-section-save")
    }

    private func deleteWritingSection(_ section: WritingListSection) {
        guard canManageWritingSections else { return }

        let itemsToUnassign = manuallySortedWritingItems.filter { $0.sectionID == section.id }
        let firstOrder = (unassignedWritingItems.compactMap(\.userOrder).max() ?? -1) + 1
        let modifiedAt = Date()
        for (index, item) in itemsToUnassign.enumerated() {
            item.assign(to: nil, order: firstOrder + index, modifiedAt: modifiedAt)
        }

        collapsedWritingSectionIDs.remove(section.id)
        WritingSectionDisclosureState.save(collapsedWritingSectionIDs)
        sectionToDelete = nil
        for (index, remainingSection) in sortedWritingSections
            .filter({ $0.id != section.id })
            .enumerated() {
            remainingSection.userOrder = index
            remainingSection.modifiedDate = modifiedAt
        }
        modelContext.delete(section)
        saveWritingOrganization(reason: "writing-section-delete")
    }

    private func moveWritingSection(_ section: WritingListSection, offset: Int) {
        guard canManageWritingSections,
              let currentIndex = sortedWritingSections.firstIndex(where: { $0.id == section.id }) else {
            return
        }

        let destinationIndex = currentIndex + offset
        guard sortedWritingSections.indices.contains(destinationIndex) else { return }

        var reorderedSections = sortedWritingSections
        reorderedSections.swapAt(currentIndex, destinationIndex)
        let modifiedAt = Date()
        for (index, reorderedSection) in reorderedSections.enumerated() {
            reorderedSection.userOrder = index
            reorderedSection.modifiedDate = modifiedAt
        }
        saveWritingOrganization(reason: "writing-section-reorder")
    }

    private func toggleWritingSection(_ sectionID: UUID) {
        withAnimation {
            if collapsedWritingSectionIDs.contains(sectionID) {
                collapsedWritingSectionIDs.remove(sectionID)
            } else {
                collapsedWritingSectionIDs.insert(sectionID)
            }
            WritingSectionDisclosureState.save(collapsedWritingSectionIDs)
        }
    }

    private func moveWritings(
        in section: WritingListSection?,
        items: [WritingListItem],
        from source: IndexSet,
        to destination: Int
    ) {
        let movedItems = source.compactMap { items.indices.contains($0) ? items[$0] : nil }
        guard itemsInMoveAreEditable(movedItems) else { return }

        var reorderedItems = items
        reorderedItems.move(fromOffsets: source, toOffset: destination)
        let modifiedAt = Date()
        for (index, item) in reorderedItems.enumerated() {
            item.assign(to: section, order: index, modifiedAt: modifiedAt)
        }
        selectedSortOrder = .byUserOrder
        saveWritingOrganization(reason: "writing-section-item-reorder")
    }

    private func deleteSectionedWritingRows(at offsets: IndexSet) {
        let items = offsets.compactMap { index -> WritingListItem? in
            guard sectionedWritingRows.indices.contains(index),
                  case .item(let item) = sectionedWritingRows[index] else {
                return nil
            }
            return item
        }
        guard !items.isEmpty else { return }
        deleteWritings(at: IndexSet(items.indices), in: items)
    }

    private func moveSectionedWritingRows(from source: IndexSet, to destination: Int) {
        let currentRows = sectionedWritingRows
        let movedItemIDs = source.compactMap { index -> String? in
            guard currentRows.indices.contains(index),
                  case .item(let item) = currentRows[index] else {
                return nil
            }
            return item.id
        }
        guard !movedItemIDs.isEmpty else { return }

        var reorderedRows = currentRows
        reorderedRows.move(fromOffsets: source, toOffset: destination)

        for movedItemID in movedItemIDs {
            guard let movedIndex = reorderedRows.firstIndex(where: { row in
                if case .item(let item) = row {
                    return item.id == movedItemID
                }
                return false
            }) else {
                continue
            }

            var destinationSection: WritingListSection?
            if movedIndex > 0 {
                for index in stride(from: movedIndex - 1, through: 0, by: -1) {
                    switch reorderedRows[index] {
                    case .section(let section):
                        destinationSection = section
                        break
                    case .unassigned:
                        destinationSection = nil
                        break
                    case .item:
                        continue
                    }
                    if case .item(_) = reorderedRows[index] {
                        continue
                    }
                    break
                }
            }

            var targetItemID: String?
            if movedIndex + 1 < reorderedRows.count {
                for index in (movedIndex + 1)..<reorderedRows.count {
                    switch reorderedRows[index] {
                    case .item(let item):
                        targetItemID = item.id
                    case .section(_), .unassigned:
                        break
                    }
                    break
                }
            }

            _ = moveWriting(
                draggedID: movedItemID,
                to: destinationSection,
                before: targetItemID
            )
        }
    }

    private func moveWriting(
        draggedID: String,
        to destinationSection: WritingListSection?,
        before targetID: String?
    ) -> Bool {
        guard let draggedItem = manuallySortedWritingItems.first(where: { $0.id == draggedID }),
              itemsInMoveAreEditable([draggedItem]) else {
            return false
        }

        let previousSectionID = draggedItem.sectionID
        var destinationItems = destinationSection.map { writingItems(in: $0) } ?? unassignedWritingItems
        destinationItems.removeAll { $0.id == draggedID }

        let insertionIndex: Int
        if let targetID,
           let targetIndex = destinationItems.firstIndex(where: { $0.id == targetID }) {
            insertionIndex = targetIndex
        } else {
            insertionIndex = destinationItems.endIndex
        }
        destinationItems.insert(draggedItem, at: insertionIndex)

        let modifiedAt = Date()
        for (index, item) in destinationItems.enumerated() {
            item.assign(to: destinationSection, order: index, modifiedAt: modifiedAt)
        }

        if previousSectionID != destinationSection?.id {
            let previousSection = previousSectionID.flatMap { id in
                writingSections.first(where: { $0.id == id })
            }
            let previousItems = previousSection.map { writingItems(in: $0) } ?? unassignedWritingItems
            for (index, item) in previousItems.enumerated() where item.id != draggedID {
                item.assign(to: previousSection, order: index, modifiedAt: modifiedAt)
            }
        }

        if let destinationSection {
            collapsedWritingSectionIDs.remove(destinationSection.id)
        } else {
            collapsedWritingSectionIDs.remove(unassignedSectionID)
        }
        WritingSectionDisclosureState.save(collapsedWritingSectionIDs)
        selectedSortOrder = .byUserOrder
        saveWritingOrganization(reason: "writing-section-item-move")
        return true
    }

    private func itemsInMoveAreEditable(_ items: [WritingListItem]) -> Bool {
        for item in items {
            switch item {
            case .project(let project):
                guard EntitlementManager.shared.canModifyContent || project.type == .blank else {
                    upgradePromptReason = .projectLimit(projectType: project.type)
                    return false
                }
            case .journal:
                guard EntitlementManager.shared.canModifyJournal() else {
                    upgradePromptReason = .journalLimit
                    return false
                }
            }
        }
        return true
    }

    private func saveWritingOrganization(reason: String) {
        WriteCoalescer.shared?.requestSave(reason: reason)
        WriteCoalescer.shared?.flush()
    }
    
    private func moveWritings(from source: IndexSet, to destination: Int) {
        if !projects.isEmpty && !EntitlementManager.shared.canModifyContent {
            upgradePromptReason = .projectLimit(projectType: .prose)
            return
        }
        if !journals.isEmpty && !EntitlementManager.shared.canModifyJournal() {
            upgradePromptReason = .journalLimit
            return
        }

        var reorderedItems = sortedWritingItems
        reorderedItems.move(fromOffsets: source, toOffset: destination)

        if selectedSortOrder != .byUserOrder {
            selectedSortOrder = .byUserOrder
        }

        let modifiedAt = Date()
        for (index, item) in reorderedItems.enumerated() {
            switch item {
            case .project(let project):
                project.userOrder = index
                project.modifiedDate = modifiedAt
            case .journal(let journal):
                journal.userOrder = index
                journal.modifiedDate = modifiedAt
            }
        }

        WriteCoalescer.shared?.requestSave(reason: "writing-list-reorder")
        WriteCoalescer.shared?.flush()
    }

    private func logProjectInventory(reason: String) {
        #if DEBUG
        print("[ProjectListDiagnostic] reason=\(reason) count=\(sortedProjects.count) sort=\(selectedSortOrder.rawValue)")
        for project in sortedProjects {
            print("[ProjectListDiagnostic] id=\(project.id.uuidString) | name=\(project.name ?? "") | userOrder=\(project.userOrder.map(String.init) ?? "nil") | trashed=\(project.isTrashed)")
        }
        #endif
    }

    private func trackProjectNameTransitions(reason: String) {
        #if DEBUG
        let now = ISO8601DateFormatter().string(from: Date())
        var currentNamesByID: [UUID: String] = [:]
        for project in sortedProjects {
            if currentNamesByID[project.id] == nil {
                currentNamesByID[project.id] = project.name ?? ""
            } else {
                print("[ProjectNameTransition] duplicateID id=\(project.id.uuidString) name=\(project.name ?? "") reason=\(reason)")
            }
        }

        if lastSeenNameByProjectID.isEmpty {
            lastSeenNameByProjectID = currentNamesByID
            print("[ProjectNameTransition] baselineCaptured at=\(now) reason=\(reason) count=\(currentNamesByID.count)")
            return
        }

        for project in sortedProjects {
            let id = project.id
            let newName = project.name ?? ""

            if let oldName = lastSeenNameByProjectID[id], oldName != newName {
                print("[ProjectNameTransition] at=\(now) reason=\(reason) id=\(id.uuidString) old='\(oldName)' new='\(newName)'")
            } else if lastSeenNameByProjectID[id] == nil {
                print("[ProjectNameTransition] at=\(now) reason=\(reason) id=\(id.uuidString) added name='\(newName)'")
            }
        }

        let removedIDs = Set(lastSeenNameByProjectID.keys).subtracting(currentNamesByID.keys)
        for removedID in removedIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            let oldName = lastSeenNameByProjectID[removedID] ?? ""
            print("[ProjectNameTransition] at=\(now) reason=\(reason) id=\(removedID.uuidString) removed old='\(oldName)'")
        }

        lastSeenNameByProjectID = currentNamesByID
        #endif
    }
}
