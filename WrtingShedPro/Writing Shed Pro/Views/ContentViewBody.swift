//
//  ContentViewBody.swift
//  Writing Shed Pro
//
//  Extracted body view for ContentView to improve compilation time
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

private struct TrialWarning: Identifiable {
    enum Kind: String {
        case threeDays
        case oneDay
        case expired
    }

    let kind: Kind
    var id: String { kind.rawValue }

    var title: String {
        switch kind {
        case .threeDays:
            return NSLocalizedString("iap.trial.warning.threeDays.title", comment: "Three trial days remain")
        case .oneDay:
            return NSLocalizedString("iap.trial.warning.oneDay.title", comment: "One trial day remains")
        case .expired:
            return NSLocalizedString("iap.trial.warning.expired.title", comment: "Trial has ended")
        }
    }

    var message: String {
        switch kind {
        case .threeDays:
            return NSLocalizedString("iap.trial.warning.threeDays.message", comment: "Three trial days warning")
        case .oneDay:
            return NSLocalizedString("iap.trial.warning.oneDay.message", comment: "One trial day warning")
        case .expired:
            return NSLocalizedString("iap.trial.warning.expired.message", comment: "Trial ended, work is read-only")
        }
    }
}

private struct AppUpdateNotice: Identifiable {
    let version: String
    var id: String { version }
}

private enum PendingSettingsImport {
    case writing
}

private struct WritingTerminologyNoticeView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "pencil.and.outline")
                .font(.system(size: 52))
                .foregroundStyle(.tint)

            VStack(spacing: 12) {
                Text(NSLocalizedString("writingTerminology.title", comment: "Writing terminology notice title"))
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                Text(NSLocalizedString("writingTerminology.message", comment: "Writing terminology notice message"))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            Button(NSLocalizedString("writingTerminology.continue", comment: "Continue to writing button")) {
                onContinue()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: 520)
        .interactiveDismissDisabled()
    }
}

// MARK: - Custom UTTypes for Writing Shed files
extension UTType {
    /// Writing Shed legacy export format (.wsd)
    static var writingShedLegacy: UTType {
        UTType(importedAs: "com.writing-shed.wsd")
    }
    
    /// Writing Shed Pro project format (.wsp)
    static var writingShedPro: UTType {
        UTType(exportedAs: "com.writing-shed.wsp")
    }

    static var scrivenerProject: UTType {
        UTType(filenameExtension: "scriv", conformingTo: .package)
            ?? UTType(importedAs: "com.literatureandlatte.scrivener.project", conformingTo: .package)
    }
}

struct ContentViewBody: View {
    let projects: [Project]
    let journals: [Journal]
    let refreshTrigger: Bool
    @Query private var writingSections: [WritingListSection]
    @Bindable var state: ContentViewState
    
    let onInitialize: () -> Void
    let onInitializeStyleSheets: () -> Void
    let onSyncNow: () -> Void
    let onHandleJSONImport: (Result<[URL], Error>) -> Void
    let onConfirmScrivenerImport: (ScrivenerProjectDraft, ScrivenerImportOptions) -> Void
    let onPrefetchProjectData: () -> Void
    let onRunMigrations: () -> Void
    @Bindable var onboardingCoordinator: OnboardingCoordinator
    let onEvaluateOnboarding: () -> Void
    let onRestartOnboarding: () -> Void
    let onOpenProject: (Project) -> Void
    
    @Environment(\.requestReview) var requestReview
    @Environment(\.modelContext) private var modelContext
    @State private var entitlementManager = EntitlementManager.shared

    @State private var showProjectTrash = false
    @State private var didProcessLaunchProjectRestore = false
    @State private var pendingSettingsImport: PendingSettingsImport?
    @State private var showTrialStartNotice = false
    @State private var trialWarning: TrialWarning?
    @State private var showTrialFeedbackPrompt = false
    @State private var selectedTrialFeedbackReason: TrialFeedbackReason?
    @State private var offerTrialFeedbackAfterStoreDismissal = false
    @State private var projectUpgradePromptReason: UpgradePromptReason?
    @State private var isConfirmingTrialMilestone = false
    @State private var hasConfirmedTrialMilestoneEntitlements = false
    @State private var appUpdateNotice: AppUpdateNotice?
    @State private var showWritingTerminologyNotice = false
    @State private var dayOneImportSummary: DayOneImportSummary?
    @State private var showDayOneImportSummary = false
    @State private var lastImportPickerKind: ImportPickerKind?

    private var trashedProjects: [Project] {
        projects.filter { $0.isTrashed == true }
    }

    private var activeJournals: [Journal] {
        journals.filter { !$0.isTrashed }
    }

    private var trashedJournals: [Journal] {
        journals.filter(\.isTrashed)
    }

    private var activeProjects: [Project] {
        return DeduplicationService.presentedProjects(
            from: projects.filter { !$0.isTrashed && !state.isProjectHidden($0.id) }
        )
    }

    private var visibleActiveProjectCount: Int {
        activeProjects.count
    }

    private var storedActiveProjectCount: Int {
        projects.filter { !$0.isTrashed }.count
    }

    private var shouldShowProjectTrashButton: Bool {
        !trashedProjects.isEmpty || !trashedJournals.isEmpty
    }

    var body: some View {
        navigationRoot
    }

    private var navigationRoot: some View {
        NavigationStack(path: $state.navigationPath) {
            navigationStackContent
                .id(refreshTrigger)
        }
        .environment(state)
        .onReceive(NotificationCenter.default.publisher(for: GuideNavigationService.openGuideSectionNotification)) { notification in
            let section = notification.userInfo?["section"] as? String
            // Open in-app HTML manual sheet — uses WKWebView with JS scrollIntoView
            // for section navigation (works on both iOS and Catalyst).
            state.htmlManualSection = section
            state.showHTMLManual = true
        }
    }

    private var projectListWithLifecycle: some View {
        projectListSection
            .environment(\.editMode, $state.editMode)
            #if !targetEnvironment(macCatalyst)
            .preferredColorScheme(state.appearancePreferences.colorScheme)
            #endif
            .onAppear {
                onInitialize()
                adoptUserOrderSortIfNeeded()
                
                // Initialize stylesheets in background (moved from Write_App)
                onInitializeStyleSheets()
                
                // Prefetch project data in background to prevent UI freeze
                onPrefetchProjectData()
                
                // Run data migrations for new features
                onRunMigrations()
                
                // Track app launch and check review in background to avoid blocking UI
                Task.detached(priority: .utility) {
                    ReviewManager.shared.recordAppLaunch()
                    
                    // Request review if appropriate (respects timing rules)
                    if let reason = ReviewManager.shared.automaticRequestReason() {
                        ReviewManager.shared.recordReviewRequest(reason: reason)
                        await MainActor.run {
                            requestReview()
                        }
                    }
                }

                restoreLastOpenedProjectIfNeeded()
                evaluateOnboardingWhenAccessIsReady()
                evaluateTrialStartNotice()
                evaluateTrialMilestones()
                evaluateWritingTerminologyNotice()
                evaluateAppUpdateNotice()
            }
            .task {
                if !entitlementManager.isLoaded {
                    await entitlementManager.configure()
                }
                evaluateOnboardingWhenAccessIsReady()
                evaluateTrialStartNotice()
                evaluateTrialMilestones()
            }
            .onChange(of: projects.count) { _, _ in
                adoptUserOrderSortIfNeeded()
                restoreLastOpenedProjectIfNeeded()
            }
            .onChange(of: projects.isEmpty && journals.isEmpty) { _, isEmpty in
                if isEmpty && state.editMode == .active {
                    withAnimation {
                        state.editMode = .inactive
                    }
                }
            }
            .onChange(of: entitlementManager.coreAccessState) { _, _ in
                evaluateOnboardingWhenAccessIsReady()
                evaluateTrialStartNotice()
                evaluateTrialMilestones()
            }
            .onChange(of: entitlementManager.isLoaded) { _, _ in
                evaluateOnboardingWhenAccessIsReady()
                evaluateTrialStartNotice()
                evaluateWritingTerminologyNotice()
                evaluateAppUpdateNotice()
            }
            .onChange(of: state.showOnboarding) { _, _ in
                evaluateTrialStartNotice()
                evaluateWritingTerminologyNotice()
                evaluateAppUpdateNotice()
            }
            .onChange(of: state.showNewSupportMessagesAlert) { _, isPresented in
                if !isPresented {
                    evaluateTrialStartNotice()
                    evaluateWritingTerminologyNotice()
                    evaluateAppUpdateNotice()
                }
            }
            .onChange(of: state.hasCompletedSupportMessageCheck) { _, hasCompleted in
                if hasCompleted {
                    evaluateTrialStartNotice()
                    evaluateWritingTerminologyNotice()
                    evaluateAppUpdateNotice()
                }
            }
            .onChange(of: showTrialStartNotice) { _, isPresented in
                if !isPresented {
                    evaluateWritingTerminologyNotice()
                    evaluateAppUpdateNotice()
                }
            }
            .onChange(of: trialWarning?.id) { _, warningID in
                if warningID == nil {
                    evaluateWritingTerminologyNotice()
                    evaluateAppUpdateNotice()
                }
            }
            .onChange(of: showWritingTerminologyNotice) { _, isPresented in
                if !isPresented {
                    evaluateAppUpdateNotice()
                }
            }
            .onChange(of: entitlementManager.currentEvaluationDate) { _, _ in
                evaluateTrialMilestones()
            }
            .navigationTitle(NSLocalizedString("contentView.title", comment: "Title of projects list"))
            .toolbar {
                ContentViewToolbar(
                    state: state,
                    projects: projects,
                    journals: activeJournals,
                    hasWritingSections: !writingSections.isEmpty,
                    onAddProject: handleAddProjectRequest
                )
            }
    }

    private func handleAddProjectRequest() {
        state.showAddProject = true
    }

    private var projectListWithPrimarySheets: some View {
        projectListWithLifecycle
            .sheet(isPresented: $state.showAddProject) {
                AddProjectSheet(isPresented: $state.showAddProject)
            }
            .sheet(isPresented: $showProjectTrash) {
                ProjectTrashBinView()
            }
            .sheet(
                isPresented: Binding(
                    get: { state.scrivenerImportDraft != nil },
                    set: { if !$0 { state.scrivenerImportDraft = nil } }
                )
            ) {
                if let draft = state.scrivenerImportDraft {
                    ScrivenerImportSheet(
                        draft: draft,
                        onCancel: { state.scrivenerImportDraft = nil },
                        onImport: { options in
                            state.scrivenerImportDraft = nil
                            onConfirmScrivenerImport(draft, options)
                        }
                    )
                }
            }
            .sheet(isPresented: $state.showSettings, onDismiss: {
                let pendingImport = pendingSettingsImport
                pendingSettingsImport = nil
                presentSettingsImportAfterDismissal(pendingImport)
            }) {
                SettingsSheet(
                    isPresented: $state.showSettings,
                    state: state,
                    projects: projects,
                    onImport: {
                        pendingSettingsImport = .writing
                    },
                    onSyncNow: onSyncNow,
                    onRestartOnboarding: onRestartOnboarding
                )
            }
            .sheet(isPresented: $state.showOnboarding) {
                OnboardingView(
                    coordinator: onboardingCoordinator,
                    onSkip: {
                        state.showOnboarding = false
                    },
                    onCreate: createOnboardingProjectAndFile
                )
            }
            .sheet(isPresented: $showWritingTerminologyNotice) {
                WritingTerminologyNoticeView {
                    AppUpdateDetector.markWritingTerminologyNoticePresented()
                    showWritingTerminologyNotice = false
                }
            }
            .sheet(isPresented: $state.showManageStyles) {
                StyleSheetListView { state.showManageStyles = false }
            }
            .sheet(isPresented: $state.showPublicationHistory) {
                NavigationStack {
                    PublicationHistoryView(project: nil)
                }
            }
    }

    private var projectListWithSecondarySheets: some View {
        projectListWithPrimarySheets
            .sheet(isPresented: $state.showAbout) {
                AboutView()
            }
            .sheet(isPresented: $state.showStore, onDismiss: handleStoreDismissal) {
                StoreView(
                    onNotNow: {
                        offerTrialFeedbackAfterStoreDismissal = entitlementManager.isCoreReadOnly
                        state.showStore = false
                    }
                )
            }
            .sheet(isPresented: $showTrialFeedbackPrompt) {
                TrialFeedbackPromptView { reason in
                    showTrialFeedbackPrompt = false
                    DispatchQueue.main.async {
                        selectedTrialFeedbackReason = reason
                    }
                }
            }
            .sheet(item: $selectedTrialFeedbackReason) { reason in
                ContactSupportView(
                    initialReportType: reason.reportType,
                    presentationMode: .feedbackOnly,
                    initialSubject: String(
                        format: NSLocalizedString(
                            "iap.trialFeedback.subject",
                            comment: "Trial feedback support subject"
                        ),
                        reason.title
                    ),
                    initialDetails: String(
                        format: NSLocalizedString(
                            "iap.trialFeedback.details",
                            comment: "Trial feedback support details"
                        ),
                        reason.title
                    ),
                    initialIncludeSyncDiagnostics: false,
                    onDismiss: { selectedTrialFeedbackReason = nil }
                )
            }
            .sheet(item: $state.projectForPageSetup) { project in
                PageSetupForm(project: project)
            }
            .sheet(isPresented: $state.showContactSupport) {
                ContactSupportView(onDismiss: { state.showContactSupport = false })
            }
            .sheet(isPresented: $state.showSupportMessages) {
                SupportMessagesView { state.showSupportMessages = false }
            }
            .sheet(isPresented: $state.showSyncDiagnostics) {
                SyncDiagnosticsView()
            }
            .sheet(isPresented: $state.showHTMLManual, onDismiss: {
                state.htmlManualSection = nil
            }) {
                HTMLManualView(section: state.htmlManualSection)
                    .presentationDetents([.large])
                    .modifier(PagePresentationSizingModifier())
            }
    }

    private var projectListWithAlerts: some View {
        projectListWithSecondarySheets
            .upgradePrompt(reason: $projectUpgradePromptReason) {
                state.showAddProject = true
            }
            .fileImporter(
                isPresented: importPickerIsPresented,
                allowedContentTypes: importPickerContentTypes,
                allowsMultipleSelection: false
            ) { result in
                handleImportPickerResult(result)
            }
            .alert(
                NSLocalizedString("journal.import.summary.title", comment: "Day One import summary"),
                isPresented: $showDayOneImportSummary
            ) {
                Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {}
            } message: {
                if let summary = dayOneImportSummary {
                    Text(
                        String(
                            format: NSLocalizedString("journal.import.summary.message", comment: "Day One import summary details"),
                            summary.journalName,
                            summary.importedEntries,
                            summary.skippedDuplicates,
                            summary.importedPhotos,
                            summary.missingPhotos,
                            summary.importedPDFEntries,
                            summary.failedPDFAttachments
                        )
                    )
                }
            }
            .alert("contentView.importError.title", isPresented: $state.showImportError) {
                Button("button.ok", role: .cancel) { }
            } message: {
                Text(state.importErrorMessage)
            }
            .alert(NSLocalizedString("messages.launchAlert.title", comment: ""), isPresented: $state.showNewSupportMessagesAlert) {
                Button(NSLocalizedString("messages.launchAlert.open", comment: "")) {
                    SupportMessagesService().acknowledgeNewMessageAlert(state.pendingSupportMessageAlertVersions)
                    state.pendingSupportMessageAlertVersions = [:]
                    state.showSupportMessages = true
                }
                Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                    SupportMessagesService().acknowledgeNewMessageAlert(state.pendingSupportMessageAlertVersions)
                    state.pendingSupportMessageAlertVersions = [:]
                }
            } message: {
                Text(NSLocalizedString("messages.launchAlert.body", comment: ""))
            }
            .alert(
                NSLocalizedString("iap.trial.started.title", comment: "Automatic trial started title"),
                isPresented: $showTrialStartNotice
            ) {
                Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) { }
            } message: {
                Text(NSLocalizedString("iap.trial.started.message", comment: "Automatic trial started message"))
            }
            .alert(item: $trialWarning) { warning in
                Alert(
                    title: Text(warning.title),
                    message: Text(warning.message),
                    primaryButton: .default(Text(NSLocalizedString("iap.fullAccess.unlock", comment: "Unlock Full Access"))) {
                        offerTrialFeedbackAfterStoreDismissal = warning.kind == .expired
                        state.showStore = true
                    },
                    secondaryButton: .cancel(Text(NSLocalizedString("iap.fullAccess.notNow", comment: "Not now"))) {
                        guard warning.kind == .expired else { return }
                        DispatchQueue.main.async {
                            showTrialFeedbackIfEligible()
                        }
                    }
                )
            }
            .alert(item: $appUpdateNotice, content: appUpdateAlert)
    }

    private func handleStoreDismissal() {
        guard offerTrialFeedbackAfterStoreDismissal else { return }
        offerTrialFeedbackAfterStoreDismissal = false

        Task {
            await entitlementManager.refreshEntitlements()
            guard !entitlementManager.hasFullAccess else { return }
            await MainActor.run {
                showTrialFeedbackIfEligible()
            }
        }
    }

    private func showTrialFeedbackIfEligible() {
        guard TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: entitlementManager.purchaseModel,
            coreAccessState: entitlementManager.coreAccessState,
            trialStartDate: entitlementManager.trialStartDate
        ) else {
            return
        }
        showTrialFeedbackPrompt = true
    }

    private var navigationStackContent: some View {
        projectListWithAlerts
            .navigationDestination(for: TextFile.self) { file in
                editorDestination(for: file)
                    .alert(NSLocalizedString("onboarding.editorIntro.title", comment: "Editor introduction title"), isPresented: $state.showOnboardingEditorIntro) {
                        Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) {
                            onboardingCoordinator.markEditorIntroShown()
                        }
                    } message: {
                        Text(NSLocalizedString("onboarding.editorIntro.body", comment: "Editor introduction body"))
                    }
            }
            .navigationDestination(for: Journal.self) { journal in
                JournalView(journal: journal)
            }
            .navigationDestination(for: JournalEntry.self) { entry in
                JournalEntryEditorView(entry: entry)
            }
            .navigationDestination(for: ProjectContentRoute.self) { route in
                projectContentDestination(for: route)
            }
    }

    private func handleDayOneImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            dayOneImportSummary = try DayOneImportService.importJournal(
                from: url,
                existingJournals: journals,
                modelContext: modelContext
            )
            showDayOneImportSummary = true
        } catch DayOneImportError.journalLimit {
            projectUpgradePromptReason = .journalLimit
        } catch {
            state.importErrorMessage = error.localizedDescription
            state.showImportError = true
        }
    }

    private func presentSettingsImportAfterDismissal(_ pendingImport: PendingSettingsImport?) {
        guard let pendingImport else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            switch pendingImport {
            case .writing:
                presentImportPicker(.writing)
            }
        }
    }

    private var importPickerIsPresented: Binding<Bool> {
        Binding(
            get: { state.importPickerKind != nil },
            set: { isPresented in
                if !isPresented {
                    if lastImportPickerKind == nil {
                        lastImportPickerKind = state.importPickerKind
                    }
                    state.importPickerKind = nil
                }
            }
        )
    }

    private var importPickerContentTypes: [UTType] {
        switch state.importPickerKind ?? lastImportPickerKind {
        case .writing:
            return [
                .writingShedLegacy,
                .writingShedPro,
                .json,
                .scrivenerProject,
                .folder,
                UTType(filenameExtension: "zip") ?? .archive
            ]
        case nil:
            return [.data]
        }
    }

    private func presentImportPicker(_ kind: ImportPickerKind) {
        lastImportPickerKind = kind
        state.importPickerKind = kind
    }

    private func handleImportPickerResult(_ result: Result<[URL], Error>) {
        let kind = state.importPickerKind ?? lastImportPickerKind
        state.importPickerKind = nil
        lastImportPickerKind = nil
        switch kind {
        case .writing:
            handleWritingImport(result)
        case nil:
            break
        }
    }

    private func handleWritingImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            var isDirectory: ObjCBool = false
            let sourceExists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if (sourceExists && isDirectory.boolValue) || url.pathExtension.lowercased() == "zip" {
                handleDayOneImport(result)
                return
            }

            guard url.pathExtension.lowercased() == "json" else {
                onHandleJSONImport(result)
                return
            }

            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            let data = try Data(contentsOf: url)
            if JournalBackupService.recognizesBackup(data) {
                handleJournalBackupImport(result)
            } else if DayOneImportService.recognizesJSON(data) {
                handleDayOneImport(result)
            } else {
                onHandleJSONImport(result)
            }
        } catch {
            state.importErrorMessage = error.localizedDescription
            state.showImportError = true
        }
    }

    private func handleJournalBackupImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            _ = try JournalBackupService.restore(
                from: url,
                existingJournals: journals,
                modelContext: modelContext
            )
        } catch JournalBackupError.journalLimit {
            projectUpgradePromptReason = .journalLimit
        } catch {
            state.importErrorMessage = error.localizedDescription
            state.showImportError = true
        }
    }

    private func evaluateOnboardingWhenAccessIsReady() {
        guard entitlementManager.isLoaded,
              entitlementManager.coreAccessState.allowsAppEntry else { return }
        onEvaluateOnboarding()
    }

    private func appUpdateAlert(for notice: AppUpdateNotice) -> Alert {
        let title = Text(NSLocalizedString("whatsNew.update.title", comment: "App updated alert title"))
        let messageFormat = NSLocalizedString("whatsNew.update.message", comment: "App updated alert message")
        let message = Text(String(format: messageFormat, notice.version))
        let viewTitle = Text(NSLocalizedString("whatsNew.update.view", comment: "View What's New button"))
        let doneTitle = Text(NSLocalizedString("common.done", comment: "Done"))

        return Alert(
            title: title,
            message: message,
            primaryButton: .default(viewTitle) {
                presentWhatsNew(for: notice.version)
            },
            secondaryButton: .cancel(doneTitle) {
                AppUpdateDetector.markPresented(version: notice.version)
            }
        )
    }

    private func presentWhatsNew(for version: String) {
        AppUpdateDetector.markPresented(version: version)
        Task { @MainActor in
            await Task.yield()
            state.htmlManualSection = "12-whats-new"
            state.showHTMLManual = true
        }
    }

    private func evaluateAppUpdateNotice() {
        guard appUpdateNotice == nil,
              entitlementManager.isLoaded,
              entitlementManager.coreAccessState.allowsAppEntry,
              !state.showOnboarding,
              !showWritingTerminologyNotice,
              !state.showNewSupportMessagesAlert,
              state.hasCompletedSupportMessageCheck,
              !showTrialStartNotice,
              trialWarning == nil,
              let version = AppUpdateDetector.pendingVersion() else { return }

        appUpdateNotice = AppUpdateNotice(version: version)
    }

    private func evaluateWritingTerminologyNotice() {
        guard !showWritingTerminologyNotice,
              appUpdateNotice == nil,
              entitlementManager.isLoaded,
              entitlementManager.coreAccessState.allowsAppEntry,
              !state.showOnboarding,
              !state.showNewSupportMessagesAlert,
              state.hasCompletedSupportMessageCheck,
              !showTrialStartNotice,
              trialWarning == nil,
              AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: storedActiveProjectCount > 0
              ) else { return }

        showWritingTerminologyNotice = true
    }

    private func evaluateTrialStartNotice() {
        guard !showTrialStartNotice,
              entitlementManager.isLoaded,
              entitlementManager.didStartAutomaticTrialThisSession,
              case .trialActive = entitlementManager.coreAccessState,
              !state.showOnboarding,
              !state.showNewSupportMessagesAlert,
              state.hasCompletedSupportMessageCheck,
              let trialStartDate = entitlementManager.trialStartDate else { return }

        let trialIdentifier = String(Int(trialStartDate.timeIntervalSince1970))
        let key = "iap.trial.notice.\(trialIdentifier).started"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        showTrialStartNotice = true
    }

    private var isTrialMilestoneEligible: Bool {
        EntitlementPolicy.shouldEvaluateTrialMilestones(
            isLoaded: entitlementManager.isLoaded,
            coreAccessState: entitlementManager.coreAccessState
        ) && entitlementManager.purchaseModel == .trialAndFullAccess
    }

    private func evaluateTrialMilestones() {
        guard isTrialMilestoneEligible, !isConfirmingTrialMilestone else { return }
        if hasConfirmedTrialMilestoneEntitlements {
            presentTrialMilestoneIfNeeded()
            return
        }

        // StoreKit can return incomplete entitlements on the first read after
        // launch (notably on Mac Catalyst), which briefly makes Full Access or
        // legacy owners look like expired trial users. Re-verify before prompting.
        isConfirmingTrialMilestone = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            await entitlementManager.refreshEntitlements()
            isConfirmingTrialMilestone = false
            hasConfirmedTrialMilestoneEntitlements = true
            presentTrialMilestoneIfNeeded()
        }
    }

    private func presentTrialMilestoneIfNeeded() {
        guard isTrialMilestoneEligible,
              let trialStartDate = entitlementManager.trialStartDate else { return }

        let trialIdentifier = String(Int(trialStartDate.timeIntervalSince1970))
        guard let remaining = entitlementManager.trialTimeRemaining else { return }
        // Launch never opens the Store on its own; an ended trial gets a
        // dismissible notice like the other trial reminders.
        let warning: TrialWarning?
        if entitlementManager.isCoreReadOnly {
            warning = TrialWarning(kind: .expired)
        } else if remaining <= 24 * 60 * 60 {
            warning = TrialWarning(kind: .oneDay)
        } else if remaining <= 3 * 24 * 60 * 60 {
            warning = TrialWarning(kind: .threeDays)
        } else {
            warning = nil
        }

        guard let warning else { return }
        let key = "iap.trial.warning.\(trialIdentifier).\(warning.kind.rawValue)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        trialWarning = warning
    }

    private var projectListSection: some View {
        VStack(spacing: 0) {
            if state.hideAllProjects && storedActiveProjectCount > visibleActiveProjectCount {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Writing is hidden")
                        .font(.headline)
                    Text("\(storedActiveProjectCount - visibleActiveProjectCount) items are hidden by the demo visibility setting.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        state.showAllProjects()
                    } label: {
                        Label("Show Hidden Writing", systemImage: "eye")
                    }
                }
                .padding()
            }

            ProjectEditableList(
                projects: activeProjects,
                journals: activeJournals,
                selectedSortOrder: $state.selectedSortOrder,
                isEditMode: Binding(
                    get: { state.editMode == .active },
                    set: { state.editMode = $0 ? .active : .inactive }
                ),
                onOpenProject: onOpenProject
            )

            if shouldShowProjectTrashButton {
                Button(action: { showProjectTrash = true }) {
                    Label(NSLocalizedString("projectTrash.title", comment: "Deleted Projects"), systemImage: "trash")
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func restoreLastOpenedProjectIfNeeded() {
        guard !didProcessLaunchProjectRestore else { return }

        guard state.navigationPath.count == 0 else { return }
        guard state.autoOpenLastProjectOnLaunch else {
            didProcessLaunchProjectRestore = true
            return
        }
        guard let projectID = state.lastOpenedProjectID,
              let project = projects.first(where: { $0.id == projectID }),
              !state.isProjectHidden(project.id) else {
            didProcessLaunchProjectRestore = true
            return
        }

        state.showProject(project, rememberForResume: false)
        didProcessLaunchProjectRestore = true
    }

    private func adoptUserOrderSortIfNeeded() {
        guard let preferredSortOrder = ProjectSortService.preferredDefaultSortOrder(
            for: projects,
            hasStoredSortOrder: state.hasStoredSortOrder
        ) else {
            return
        }

        if state.selectedSortOrder != preferredSortOrder {
            state.selectedSortOrder = preferredSortOrder
        }
    }

    @ViewBuilder
    private func editorDestination(for file: TextFile) -> some View {
        let isNamedCoverInMatterFolder = (file.parentFolder?.isFrontMatterFolder == true || file.parentFolder?.isBackMatterFolder == true)
            && (file.name == FrontMatterItem.frontCover.fileName || file.name == BackMatterItem.backCover.fileName)

        if let project = file.project,
           project.type == .drama,
           let folder = file.parentFolder,
           FolderCapabilityService.isContentFolder(folder) {
            DramaSceneEditorView(file: file, project: project)
        } else if file.isCoverFile || isNamedCoverInMatterFolder {
            CoverImageEditorView(file: file)
        } else if let project = file.project,
                  BackMatterGeneratedContentView.isGeneratedBackMatterFile(file) {
            BackMatterGeneratedContentView(file: file, project: project)
        } else {
            FileEditView(file: file)
        }
    }

    @ViewBuilder
    private func projectContentDestination(for route: ProjectContentRoute) -> some View {
        if let project = projects.first(where: { $0.id == route.projectID }) {
            switch project.type {
            case .blank:
                if let filesFolder = contentFolder(named: "Files", for: project) {
                    FolderFilesView(folder: filesFolder)
                } else {
                    ContentUnavailableView(
                        NSLocalizedString("blankWriting.filesUnavailable.title", comment: "Blank writing files unavailable"),
                        systemImage: "folder.badge.questionmark"
                    )
                }
            case .prose:
                ProseListView(project: project)
            case .poetry:
                if let poemsFolder = contentFolder(named: "Poems", for: project) {
                    FolderFilesView(folder: poemsFolder)
                } else {
                    ContentUnavailableView(
                        NSLocalizedString("folder.notFound.title", comment: "Folder not found"),
                        systemImage: "folder.badge.questionmark"
                    )
                }
            case .fiction, .drama:
                SceneListView(project: project)
            }
        }
    }

    private func contentFolder(named name: String, for project: Project) -> Folder? {
        let projectID = project.id
        let descriptor = FetchDescriptor<Folder>(
            predicate: #Predicate<Folder> { folder in
                folder.name == name && folder.project?.id == projectID
            }
        )
        return try? modelContext.fetch(descriptor).first
    }

    private func createOnboardingProjectAndFile(_ defaults: OnboardingDefaults, projectName: String, fileName: String) throws {
        let (project, file) = try OnboardingCreationService.createStarterProjectAndFile(
            defaults: defaults,
            projectName: projectName,
            fileName: fileName,
            allProjects: projects,
            modelContext: modelContext
        )

        onboardingCoordinator.markCompleted()
        state.showOnboarding = false
        state.showProjectAndFile(project, file: file)

        guard !onboardingCoordinator.hasShownEditorIntro else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            state.showOnboardingEditorIntro = true
        }
    }
}
