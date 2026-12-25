//
//  Write_App.swift
//  Write!
//
//  Created by Keith Lander on 21/10/2025.
//

import SwiftUI
import SwiftData
import CloudKit
import CoreData
import Ensembles
import EnsemblesCloudKit
import EnsemblesSwiftData
import os

enum LargeStoreRecoveryPolicy {
    private static let syncAttemptInProgressKey = "largeStoreSyncAttemptInProgressV2"
    private static let automaticRetryUsedKey = "largeStoreAutomaticRetryUsed"
    private static let manualRetryRequestedKey = "largeStoreManualRetryRequested"

    enum LaunchAction: Equatable {
        case normal
        case automaticRetry
        case manualRetry
        case recovery
    }

    static func shouldUseRecovery(
        storeByteCount: UInt64,
        physicalMemoryByteCount: UInt64,
        isIOSDevice: Bool,
        previousSyncAttemptDidNotComplete: Bool
    ) -> Bool {
        guard isIOSDevice,
              previousSyncAttemptDidNotComplete,
              physicalMemoryByteCount > 0 else {
            return false
        }
        return storeByteCount >= physicalMemoryByteCount / 4
    }

    static func launchAction(
        previousSyncAttemptDidNotComplete: Bool,
        automaticRetryUsed: Bool,
        manualRetryRequested: Bool
    ) -> LaunchAction {
        guard previousSyncAttemptDidNotComplete else { return .normal }
        if manualRetryRequested { return .manualRetry }
        return automaticRetryUsed ? .recovery : .automaticRetry
    }

    static func prepareForLaunch(defaults: UserDefaults) -> LaunchAction {
        let action = launchAction(
            previousSyncAttemptDidNotComplete: defaults.bool(forKey: syncAttemptInProgressKey),
            automaticRetryUsed: defaults.bool(forKey: automaticRetryUsedKey),
            manualRetryRequested: defaults.bool(forKey: manualRetryRequestedKey)
        )
        defaults.removeObject(forKey: manualRetryRequestedKey)
        switch action {
        case .automaticRetry, .manualRetry:
            defaults.set(true, forKey: automaticRetryUsedKey)
        case .normal:
            defaults.removeObject(forKey: automaticRetryUsedKey)
        case .recovery:
            break
        }
        return action
    }

    static func markSyncAttempt(defaults: UserDefaults) {
        defaults.set(true, forKey: syncAttemptInProgressKey)
    }

    static func requestManualRetry(defaults: UserDefaults) {
        defaults.set(true, forKey: manualRetryRequestedKey)
    }

    static func recordSyncSuccess(defaults: UserDefaults) {
        defaults.removeObject(forKey: syncAttemptInProgressKey)
        defaults.removeObject(forKey: automaticRetryUsedKey)
        defaults.removeObject(forKey: manualRetryRequestedKey)
    }
}

enum EnsemblesSyncExecutionPolicy {
    static func usesControlledSync(isIOSDevice: Bool) -> Bool {
        isIOSDevice
    }

    static func suppressesRebase(isIOSDevice: Bool) -> Bool {
        isIOSDevice
    }
}

@main
struct Write_App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var writeCoalescer: WriteCoalescer
    @State private var syncHealthMonitor: SyncHealthMonitor
    static private(set) var activeEnsemblesContainer: SwiftDataEnsembleContainer?
    static private(set) var activeEnsemblesContainerActivatedAt: Date?
    static private(set) var hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = false
    static private(set) var hasObservedEnsemblesDataThisLaunch = false
    static private(set) var initialEnsemblesImportUnavailable = false
    static private(set) var hasObservedPartialEnsemblesStoreThisLaunch = false
    static private(set) var hasObservedCatastrophicEmptyEnsemblesStoreThisLaunch = false
    static private(set) var storeUnregisteredBlockedThisLaunch = false
    static private(set) var partialStoreBlockedThisLaunch = false
    static private(set) var currentEnsemblesSeedPolicy = "not initialized"
    static private(set) var ensemblesMergeSaveCooldownUntil: Date?
    static private(set) var ensemblesMergeConflictCooldownUntil: Date?
    private static var pendingLocalChangeSyncTask: Task<Void, Never>?
    private static var partialStoreQuarantineTask: Task<Void, Never>?
    private static var localChangeSyncInProgress = false
    static let minimumEnsemblesStartupWriteDelay: TimeInterval = 15
    static let ensemblesPostMergeSaveCooldown: TimeInterval = 10
    static let ensemblesMergeConflictSaveCooldown: TimeInterval = 90
    private static let ensemblesMergeBatchSizes = [
        "Version": 10,
        "TextFile": 50,
        "CommentModel": 50,
        "FootnoteModel": 50,
        "SubmittedFile": 50,
        "JournalEntry": 50,
        "NoteEntry": 50
    ]
    private static let ensemblesAutoSyncUserDefaultsKey = "ensemblesAutoSyncEnabled"
    static let localRecoveryModeOnNextLaunchKey = "localRecoveryModeOnNextLaunch"
    static let resetLocalEnsemblesStoreOnNextLaunchKey = "resetLocalEnsemblesStoreOnNextLaunch"
    static let detachLocalEnsemblesBeforeResetOnNextLaunchKey = "detachLocalEnsemblesBeforeResetOnNextLaunch"
    static let excludeLocalDataOnNextEnsemblesAttachKey = "excludeLocalDataOnNextEnsemblesAttach"
    static let sourceReseedPendingKey = "sourceReseedPending"
    static let verifiedSourceCountsKey = "WritingShedProConfigurationV5VerifiedSourceCounts"
    static let v3BaselinePublishedKey = "WritingShedProConfigurationV5BaselinePublished"
    private static let legacyLargeStoreSyncAttemptInProgressKey = "largeStoreSyncAttemptInProgress"
    private static let modelConfigurationName = "WritingShedProConfigurationV2"
    private static let localStoreURL = URL.documentsDirectory.appending(path: "writingshed.sqlite")
    #if DEBUG
    static let ensembleIdentifier = "WritingShedProConfigurationV5Debug"
    #else
    static let ensembleIdentifier = "WritingShedProConfigurationV5"
    #endif

    private static let largeStoreByteCountAtLaunch: UInt64? = {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        let arguments = ProcessInfo.processInfo.arguments
        guard !arguments.contains("--wsp-force-ensembles"),
              let attributes = try? FileManager.default.attributesOfItem(atPath: localStoreURL.path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }

        let storeByteCount = size.uint64Value
        return LargeStoreRecoveryPolicy.shouldUseRecovery(
            storeByteCount: storeByteCount,
            physicalMemoryByteCount: ProcessInfo.processInfo.physicalMemory,
            isIOSDevice: true,
            previousSyncAttemptDidNotComplete: true
        ) ? storeByteCount : nil
        #else
        return nil
        #endif
    }()

    private static let largeStoreRecoveryLaunchAction: LargeStoreRecoveryPolicy.LaunchAction = {
        guard largeStoreByteCountAtLaunch != nil else { return .normal }
        return LargeStoreRecoveryPolicy.prepareForLaunch(defaults: .standard)
    }()

    static var isAutomaticLargeStoreRecoveryEnabled: Bool {
        !isExplicitLocalRecoveryModeEnabled && largeStoreRecoveryLaunchAction == .recovery
    }

    static func requestLargeStoreSyncRetry() {
        guard isAutomaticLargeStoreRecoveryEnabled else { return }
        LargeStoreRecoveryPolicy.requestManualRetry(defaults: .standard)
        logToFile("🔄 [Ensembles] User requested a large-store sync retry on next launch")
    }

    private static let isExplicitLocalRecoveryModeEnabled: Bool = {
        let environment = ProcessInfo.processInfo.environment
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--wsp-local-recovery") ||
            environment["WSP_LOCAL_RECOVERY"] == "1" ||
            UserDefaults.standard.bool(forKey: localRecoveryModeOnNextLaunchKey)
    }()

    static var isLocalRecoveryModeEnabled: Bool {
        isExplicitLocalRecoveryModeEnabled || isAutomaticLargeStoreRecoveryEnabled
    }

    private static var shouldAutoSyncEnsembles: Bool {
        if UserDefaults.standard.bool(forKey: detachLocalEnsemblesBeforeResetOnNextLaunchKey) { return false }
        if EnsemblesSyncExecutionPolicy.usesControlledSync(isIOSDevice: isPhysicalIOSDevice) { return false }
        let environment = ProcessInfo.processInfo.environment
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ensembles-manual-sync") { return false }
        if arguments.contains("--ensembles-auto-sync") { return true }
        if environment["WSP_ENSEMBLES_AUTOSYNC"] == "1" { return true }
        if environment["WSP_ENSEMBLES_AUTOSYNC"] == "0" { return false }
        if UserDefaults.standard.object(forKey: ensemblesAutoSyncUserDefaultsKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: ensemblesAutoSyncUserDefaultsKey)
    }

    private static var isPhysicalIOSDevice: Bool {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    static func ensemblesSyncOptions(storeHasData: Bool) -> SyncOptions {
        var options: SyncOptions = EnsemblesSyncExecutionPolicy.suppressesRebase(
            isIOSDevice: isPhysicalIOSDevice
        ) ? .suppressRebase : .none
        if !storeHasData {
            options.insert(.suppressCloudFileDeposition)
        }
        return options
    }

    private static var isUsingEnsemblesSync: Bool {
        activeEnsemblesContainer != nil
    }

    static let modelTypes: [any PersistentModel.Type] = [
        WritingListSection.self,
        Journal.self,
        JournalEntry.self,
        Project.self,
        Folder.self,
        TextFile.self,
        Version.self,
        TrashItem.self,
        StyleSheet.self,
        TextStyleModel.self,
        PageSetup.self,
        PrinterPaper.self,
        // Feature 008b: Publication Management
        Publication.self,
        Submission.self,
        SubmittedFile.self,
        // Feature 014: Comments
        CommentModel.self,
        // Feature 015: Footnotes
        FootnoteModel.self,
        // Feature 021 Phase 2: Custom Poetry Forms
        PoetryFormModel.self,
        // Feature 022: Smart Fiction Creation
        StoryScene.self,
        Chapter.self,
        Character.self,
        Location.self,
        CustomAttribute.self,
        PlotElement.self,
        // Drama
        Act.self,
        // Prose
        ProseSection.self,
        // Feature 036: Project Folder Revamp
        PoetryCollection.self,
        Book.self,
        // Join tables for CloudKit-compatible many-to-many relationships
        TextFileSectionLink.self,
        TextFileCollectionLink.self,
        SceneChapterLink.self,
        SceneActLink.self,
        SceneBookLink.self,
        ScenePlotElementLink.self,
        SceneCharacterLink.self,
        CharacterPlotElementLink.self,
        LocationPlotElementLink.self,
        SceneLocationLink.self,
        // Reference & metadata models (explicit registration for CloudKit schema deployment)
        NoteEntry.self,
        GlossaryEntry.self,
        ReferenceEntry.self,
        CitationEntry.self,
        IndexEntry.self,
        ContributorEntry.self,
        ImageStyle.self
    ]
    
    var sharedModelContainer: ModelContainer = {
        EnsemblesConfiguration.configure()
        UserDefaults.standard.removeObject(forKey: Write_App.legacyLargeStoreSyncAttemptInProgressKey)

        // Register early so the CloudKit-backed sync layer can receive pushes.
        if Thread.isMainThread {
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            DispatchQueue.main.sync {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        #if DEBUG
        print("📱 [Write_App] registerForRemoteNotifications called BEFORE container init")
        #endif

        if UserDefaults.standard.bool(forKey: "resetSyncOnNextLaunch") {
            UserDefaults.standard.removeObject(forKey: "resetSyncOnNextLaunch")
            Write_App.logToFile("ℹ️ [Ensembles] Ignored legacy resetSyncOnNextLaunch flag")
        }
        
        let schema = Schema(Write_App.modelTypes)
        
        #if DEBUG
        print("☁️ [Write_App] Initializing ModelContainer with Ensembles CloudKit sync")
        #endif
        
        let storeURL = Write_App.localStoreURL
        let eventDataDirectory = URL.documentsDirectory.appending(path: "EnsemblesEventData", directoryHint: .isDirectory)

        if UserDefaults.standard.bool(forKey: Write_App.resetLocalEnsemblesStoreOnNextLaunchKey) {
            UserDefaults.standard.removeObject(forKey: Write_App.resetLocalEnsemblesStoreOnNextLaunchKey)
            Write_App.backupAndResetLocalEnsemblesStore(storeURL: storeURL, eventDataDirectory: eventDataDirectory)
        }

        if Write_App.isLocalRecoveryModeEnabled {
            do {
                let container = try Write_App.makeLocalModelContainer(schema: schema, storeURL: storeURL)
                if Write_App.isAutomaticLargeStoreRecoveryEnabled,
                   let storeByteCount = Write_App.largeStoreByteCountAtLaunch {
                    Write_App.logErrorToFile(
                        "🛟 [Ensembles] Automatic large-store recovery enabled after interrupted retry; opening \(storeByteCount) byte local store without sync"
                    )
                }
                #if DEBUG
                print("🛟 [Write_App] Local recovery mode active — opening local store without Ensembles")
                #endif
                Write_App.logToFile("🛟 [Ensembles] Local recovery mode active; opening local store without sync")
                return container
            } catch {
                let nsError = error as NSError
                Write_App.logErrorToFile("❌ [Ensembles] Local recovery mode failed to open local store: domain=\(nsError.domain) code=\(nsError.code) \(nsError.localizedDescription)")
                fatalError("❌ [Write_App] Local Recovery Mode cannot open the local ModelContainer: \(error)")
            }
        }

        if let storeByteCount = Write_App.largeStoreByteCountAtLaunch {
            LargeStoreRecoveryPolicy.markSyncAttempt(defaults: .standard)
            switch Write_App.largeStoreRecoveryLaunchAction {
            case .automaticRetry:
                Write_App.logToFile("🔄 [Ensembles] Automatically retrying interrupted large-store sync")
            case .manualRetry:
                Write_App.logToFile("🔄 [Ensembles] Retrying large-store sync at user request")
            case .normal, .recovery:
                break
            }
            Write_App.logToFile(
                "ℹ️ [Ensembles] Monitoring large-store sync attempt for \(storeByteCount) byte local store"
            )
        }

        UserDefaults.standard.removeObject(forKey: "refreshEnsemblesCloudListingOnNextLaunch")

        #if DEBUG
        print("☁️ [Write_App] Initializing SwiftDataEnsembleContainer with CloudKit backend")
        #endif
        Write_App.logToFile("☁️ [Ensembles] Initializing SwiftDataEnsembleContainer")

        do {
            try FileManager.default.createDirectory(at: eventDataDirectory, withIntermediateDirectories: true)
        } catch {
            Write_App.logErrorToFile("❌ [Ensembles] Failed to create local event data directory: \(error.localizedDescription)")
        }

        let cloudFileSystem = CloudKitFileSystem(
            privateDatabaseForUbiquityContainerIdentifier: "iCloud.com.appworks.writingshedpro",
            schemaVersion: .v2
        )
        let localStoreWasMissingAtLaunch = !FileManager.default.fileExists(atPath: storeURL.path)
        if localStoreWasMissingAtLaunch {
            UserDefaults.standard.set(true, forKey: Write_App.excludeLocalDataOnNextEnsemblesAttachKey)
            Write_App.logToFile("🛟 [Ensembles] Local store file missing; letting Ensembles create and sync the store")
        }
        let shouldExcludeLocalData = localStoreWasMissingAtLaunch || UserDefaults.standard.bool(
            forKey: Write_App.excludeLocalDataOnNextEnsemblesAttachKey
        )
        let seedPolicy: SeedPolicy = shouldExcludeLocalData ? .excludeLocalData : .mergeAllData
        Write_App.currentEnsemblesSeedPolicy = shouldExcludeLocalData
            ? "excludeLocalData (fresh follower)"
            : "mergeAllData (existing store)"
        Write_App.logToFile("☁️ [Ensembles] Seed policy: \(Write_App.currentEnsemblesSeedPolicy)")
        let configuration = EnsembleContainerConfiguration(
            autoSyncPolicy: Write_App.shouldAutoSyncEnsembles ? .all : .manual,
            timerInterval: 120,
            seedPolicy: seedPolicy,
            compatibilityMode: .ensembles3,
            mergeBatchSizes: Write_App.ensemblesMergeBatchSizes,
            localDataRootDirectoryURL: eventDataDirectory
        )
        Write_App.logToFile(
            "✅ [Ensembles] Configured merge batch sizes: Version=10, TextFile=50, CommentModel=50, FootnoteModel=50, SubmittedFile=50, JournalEntry=50, NoteEntry=50"
        )

        let ensemblesContainer = Write_App.makePreopenedEnsemblesContainer(
            schema: schema,
            storeURL: storeURL,
            localStoreWasMissingAtLaunch: localStoreWasMissingAtLaunch,
            cloudFileSystem: cloudFileSystem,
            configuration: configuration
        )

        if let ensemblesContainer {
            let stableGlobalIdentifiers: @Sendable ([NSManagedObject]) -> [String] = { objects in
                objects.map { object in
                    if let id = object.value(forKey: "id") as? NSUUID {
                        return id.uuidString
                    }
                    if let id = object.value(forKey: "id") as? UUID {
                        return id.uuidString
                    }

                    let entityName = object.entity.name ?? "UnknownEntity"
                    Task { @MainActor in
                        Write_App.logErrorToFile("❌ [Ensembles] Missing stable UUID for global identifier: \(entityName)")
                    }
                    return "missing-global-id-\(entityName)"
                }
            }
            ensemblesContainer.globalIdentifiers = stableGlobalIdentifiers
            ensemblesContainer.ensemble.globalIdentifiers = stableGlobalIdentifiers
            ensemblesContainer.didEncounterError = { error in
                Task { @MainActor in
                    Write_App.logErrorToFile("❌ [Ensembles] Encountered error: \(Write_App.detailedErrorDescription(error))")
                    Write_App.deferLocalSavesIfMergeConflict(error)
                }
            }
            ensemblesContainer.didForceDetach = { error in
                Task { @MainActor in
                    Write_App.logErrorToFile("⚠️ [Ensembles] Forced detach: \(Write_App.detailedErrorDescription(error))")
                    Write_App.handleForcedEnsemblesDetach(error, container: ensemblesContainer)
                }
            }
            ensemblesContainer.didSaveMergeChanges = { _ in
                Task { @MainActor in
                    Write_App.logToFile("✅ [Ensembles] Merge changes saved")
                    if Write_App.detectCatastrophicEmptyStoreAfterMerge(
                        modelContainer: ensemblesContainer.modelContainer,
                        reason: "merge changes saved"
                    ) {
                        return
                    }
                    NotificationCenter.default.post(name: .writingShedProSyncDidUpdateLocalData, object: nil)
                    Write_App.deferLocalSavesForEnsemblesMerge(
                        reason: "merge changes saved",
                        duration: Write_App.ensemblesPostMergeSaveCooldown
                    )
                    await Write_App.recordAutoSyncSuccessAfterIdle(ensemblesContainer, reason: "merge changes saved")
                }
            }
            Write_App.activeEnsemblesContainer = ensemblesContainer
            Write_App.activeEnsemblesContainerActivatedAt = Date()
            Write_App.hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = false
            Write_App.hasObservedEnsemblesDataThisLaunch = false
            Write_App.initialEnsemblesImportUnavailable = false
            Write_App.hasObservedPartialEnsemblesStoreThisLaunch = false
            Write_App.hasObservedCatastrophicEmptyEnsemblesStoreThisLaunch = false
            Write_App.storeUnregisteredBlockedThisLaunch = false
            Write_App.partialStoreBlockedThisLaunch = false
            let container = ensemblesContainer.modelContainer
            container.mainContext.autosaveEnabled = false
            #if DEBUG
            print("✅ [Write_App] SwiftDataEnsembleContainer active")
            #endif
            Write_App.logToFile("✅ [Ensembles] SwiftDataEnsembleContainer active")
            if UserDefaults.standard.bool(forKey: Write_App.detachLocalEnsemblesBeforeResetOnNextLaunchKey) {
                Task { @MainActor in
                    await Write_App.detachForQueuedLocalReset(ensemblesContainer)
                }
            }
            return container
        }

        Write_App.logErrorToFile("⚠️ [Ensembles] SwiftDataEnsembleContainer initialization failed; opening local store without sync")
        if localStoreWasMissingAtLaunch {
            Write_App.initialEnsemblesImportUnavailable = true
            Write_App.logErrorToFile("⚠️ [Ensembles] Initial sync import unavailable; suppressing local seed data until sync attach is fixed")
        }
        #if DEBUG
        print("⚠️ [Write_App] Ensembles container initialization failed; opening local store without sync")
        #endif

        do {
            return try Write_App.makeLocalModelContainer(schema: schema, storeURL: storeURL)
        } catch {
            fatalError("❌ [Write_App] Unable to open local ModelContainer: \(error)")
        }
    }()

    init() {
        let coalescer = WriteCoalescer(modelContext: sharedModelContainer.mainContext)
        WriteCoalescer.shared = coalescer
        _writeCoalescer = State(initialValue: coalescer)

        let monitor = SyncHealthMonitor(modelContainer: sharedModelContainer)
        coalescer.syncHealthMonitor = monitor
        _syncHealthMonitor = State(initialValue: monitor)
        
        // Log CloudKit configuration for debugging
        #if DEBUG
        print("========================================")
        #endif
        #if DEBUG
        print("🚀 Writing Shed Pro APP LAUNCHED")
        #endif
        #if DEBUG
        print("========================================")
        #endif
        #if DEBUG
        print("🚀 App initializing...")
        #endif
        
        #if DEBUG
        print("✅ [Ensembles Config] CloudKit container: iCloud.com.appworks.writingshedpro")
        #endif
        #if DEBUG
        print("✅ [Ensembles Config] Database: private")
        #endif
        // Log to file for TestFlight diagnostics
        Write_App.logToFile("========================================")
        Write_App.logToFile("🚀 Writing Shed Pro APP LAUNCHED")
        Write_App.logToFile("========================================")
        Write_App.logToFile("🚀 App initializing...")
        Write_App.logToFile("✅ [Ensembles Config] CloudKit container: iCloud.com.appworks.writingshedpro")
        Write_App.logToFile("✅ [Ensembles Config] Database: private")
        #if DEBUG
        let buildConfiguration = "Debug"
        #else
        let buildConfiguration = "Release"
        #endif
        Write_App.logToFile("✅ [App Config] Build configuration: \(buildConfiguration)")
        Write_App.logToFile("✅ [App Config] Bundle identifier: \(Bundle.main.bundleIdentifier ?? "unknown")")
        Write_App.logToFile("ℹ️ [CloudKit Config] Environment is selected by the installed provisioning profile")
        
    }

    private static func makeLocalModelContainer(schema: Schema, storeURL: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            Write_App.modelConfigurationName,
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = true
        return container
    }

    private static func makePreopenedEnsemblesContainer(
        schema: Schema,
        storeURL: URL,
        localStoreWasMissingAtLaunch: Bool,
        cloudFileSystem: CloudFileSystem,
        configuration: EnsembleContainerConfiguration
    ) -> SwiftDataEnsembleContainer? {
        Write_App.logToFile("⚠️ [Ensembles] StoreURL initializer failed; trying pre-opened ModelContainer fallback")
        do {
            let localContainer = try Write_App.makeLocalModelContainer(schema: schema, storeURL: storeURL)
            localContainer.mainContext.autosaveEnabled = false
            let context = ModelContext(localContainer)
            let projectCount = try context.fetchCount(FetchDescriptor<Project>())
            let folderCount = try context.fetchCount(FetchDescriptor<Folder>())
            let fileCount = try context.fetchCount(FetchDescriptor<TextFile>())
            let versionCount = try context.fetchCount(FetchDescriptor<Version>())
            let publicationCount = try context.fetchCount(FetchDescriptor<Publication>())
            let sceneCount = try context.fetchCount(FetchDescriptor<StoryScene>())
            let requiresVerifiedSource = UserDefaults.standard.bool(forKey: Write_App.sourceReseedPendingKey)
            let expectedCounts = UserDefaults.standard.dictionary(forKey: Write_App.verifiedSourceCountsKey) as? [String: Int]
            let actualCounts = [
                "projects": projectCount,
                "folders": folderCount,
                "files": fileCount,
                "versions": versionCount,
                "publications": publicationCount,
                "scenes": sceneCount
            ]
            let matchesVerifiedSource = expectedCounts == actualCounts
            let isPartial = Write_App.isPartialEnsemblesStore(
                projectCount: projectCount,
                folderCount: folderCount,
                fileCount: fileCount,
                versionCount: versionCount,
                publicationCount: publicationCount,
                sceneCount: sceneCount
            )

            Write_App.logToFile("🔎 [Ensembles] Pre-attach store URL=\(storeURL.standardizedFileURL.path) existedAtLaunch=\(!localStoreWasMissingAtLaunch) verifiedSourceRequired=\(requiresVerifiedSource) verifiedSourceMatches=\(matchesVerifiedSource) projects=\(projectCount) folders=\(folderCount) files=\(fileCount) versions=\(versionCount) publications=\(publicationCount) scenes=\(sceneCount)")

            if isPartial || (requiresVerifiedSource && !matchesVerifiedSource) {
                Write_App.storeUnregisteredBlockedThisLaunch = true
                Write_App.initialEnsemblesImportUnavailable = true
                Write_App.logErrorToFile("🛑 [Ensembles] Pre-attach store verification blocked V5 attachment; preserving local store without sync")
                return nil
            }

            Write_App.logToFile("✅ [Ensembles] Local ModelContainer verified before Ensembles attach")
            return SwiftDataEnsembleContainer(
                name: Write_App.ensembleIdentifier,
                modelContainer: localContainer,
                modelTypes: Write_App.modelTypes,
                cloudFileSystem: cloudFileSystem,
                configuration: configuration
            )
        } catch {
            let nsError = error as NSError
            Write_App.logErrorToFile("❌ [Ensembles] Local ModelContainer fallback failed: domain=\(nsError.domain) code=\(nsError.code) \(nsError.localizedDescription)")
            if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
                Write_App.logErrorToFile("   underlying: domain=\(underlying.domain) code=\(underlying.code) \(underlying.localizedDescription)")
            }
            return nil
        }
    }

    private static func backupAndResetLocalEnsemblesStore(storeURL: URL, eventDataDirectory: URL) {
        let fileManager = FileManager.default
        let documentsDirectory = storeURL.deletingLastPathComponent()
        let timestamp = Int(Date().timeIntervalSince1970)
        let backupDirectory = documentsDirectory.appending(path: "LocalSyncResetBackup_\(timestamp)", directoryHint: .isDirectory)

        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        } catch {
            Write_App.logErrorToFile("❌ [Ensembles] Local reset backup directory failed: \(error.localizedDescription)")
            return
        }

        let storeFiles = ((try? fileManager.contentsOfDirectory(
            at: documentsDirectory,
            includingPropertiesForKeys: nil
        )) ?? [])
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix("writingshed.sqlite") || name.hasPrefix(".writingshed.sqlite")
            }

        for sourceURL in storeFiles where fileManager.fileExists(atPath: sourceURL.path) {
            let destinationURL = backupDirectory.appending(path: sourceURL.lastPathComponent)
            do {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                Write_App.logToFile("💾 [Ensembles] Backed up \(sourceURL.lastPathComponent) for local reset")
            } catch {
                Write_App.logErrorToFile("❌ [Ensembles] Failed to back up \(sourceURL.lastPathComponent): \(error.localizedDescription)")
                return
            }
        }

        if fileManager.fileExists(atPath: eventDataDirectory.path) {
            let eventBackupURL = backupDirectory.appending(path: eventDataDirectory.lastPathComponent, directoryHint: .isDirectory)
            do {
                try fileManager.copyItem(at: eventDataDirectory, to: eventBackupURL)
                Write_App.logToFile("💾 [Ensembles] Backed up EnsemblesEventData for local reset")
            } catch {
                Write_App.logErrorToFile("❌ [Ensembles] Failed to back up EnsemblesEventData: \(error.localizedDescription)")
                return
            }
        }

        for sourceURL in storeFiles where fileManager.fileExists(atPath: sourceURL.path) {
            do {
                try fileManager.removeItem(at: sourceURL)
                Write_App.logToFile("🗑️ [Ensembles] Removed local \(sourceURL.lastPathComponent) for sync reset")
            } catch {
                Write_App.logErrorToFile("❌ [Ensembles] Failed to remove \(sourceURL.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if fileManager.fileExists(atPath: eventDataDirectory.path) {
            do {
                try fileManager.removeItem(at: eventDataDirectory)
                Write_App.logToFile("🗑️ [Ensembles] Removed local EnsemblesEventData for sync reset")
            } catch {
                Write_App.logErrorToFile("❌ [Ensembles] Failed to remove EnsemblesEventData: \(error.localizedDescription)")
            }
        }

        clearEnsemblesCloudKitListingCaches()

        DeduplicationService.clearAllTombstones()
        Write_App.logToFile("🪦 [Ensembles] Cleared tombstones during local sync reset")

        UserDefaults.standard.set(true, forKey: Write_App.excludeLocalDataOnNextEnsemblesAttachKey)
        Write_App.logToFile("✅ [Ensembles] Local sync reset completed; backup=\(backupDirectory.lastPathComponent)")
    }

    @discardableResult
    static func clearEnsemblesCloudKitListingCaches() -> Bool {
        let fileManager = FileManager.default
        let searchRoots = [
            URL.cachesDirectory,
            URL.documentsDirectory.appending(path: "EnsemblesEventData", directoryHint: .isDirectory)
        ]
        var succeeded = true

        for searchRoot in searchRoots {
            guard let enumerator = fileManager.enumerator(
                at: searchRoot,
                includingPropertiesForKeys: nil
            ) else { continue }

            for case let url as URL in enumerator where url.lastPathComponent.hasSuffix(".cdecloudkitcache.v3") {
                do {
                    try fileManager.removeItem(at: url)
                    Write_App.logToFile("🗑️ [Ensembles] Removed CloudKit listing cache \(url.lastPathComponent)")
                } catch {
                    succeeded = false
                    Write_App.logErrorToFile("❌ [Ensembles] Failed to remove CloudKit listing cache: \(error.localizedDescription)")
                }
            }
        }

        let transitDownloadDirectory = URL.documentsDirectory
            .appending(path: "EnsemblesEventData/transitcache", directoryHint: .isDirectory)
            .appending(path: ensembleIdentifier, directoryHint: .isDirectory)
            .appending(path: "download", directoryHint: .isDirectory)
        if fileManager.fileExists(atPath: transitDownloadDirectory.path) {
            do {
                try fileManager.removeItem(at: transitDownloadDirectory)
                Write_App.logToFile("🗑️ [Ensembles] Removed stale cloud download staging")
            } catch {
                succeeded = false
                Write_App.logErrorToFile("❌ [Ensembles] Failed to remove stale cloud download staging: \(error.localizedDescription)")
            }
        }

        return succeeded
    }

    @MainActor
    private static func detachForQueuedLocalReset(_ ensemblesContainer: SwiftDataEnsembleContainer) async {
        Write_App.logToFile("🔌 [Ensembles] Launch-time detach before local reset started (isAttached=\(ensemblesContainer.isAttached), activity=\(String(describing: ensemblesContainer.currentActivity)))")
        do {
            if ensemblesContainer.isAttached {
                try await ensemblesContainer.detach()
            }
            UserDefaults.standard.removeObject(forKey: Write_App.detachLocalEnsemblesBeforeResetOnNextLaunchKey)
            UserDefaults.standard.set(true, forKey: Write_App.resetLocalEnsemblesStoreOnNextLaunchKey)
            Write_App.logToFile("✅ [Ensembles] Launch-time detach completed; local reset queued for next launch")
        } catch {
            Write_App.logErrorToFile("❌ [Ensembles] Launch-time detach before local reset failed: \(Write_App.detailedErrorDescription(error))")
        }
    }

    static func detailedErrorDescription(_ error: Error) -> String {
        detailedNSErrorDescription(error as NSError)
    }

    @MainActor
    private static func handleForcedEnsemblesDetach(_ error: Error, container: SwiftDataEnsembleContainer) {
        hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = false
        hasObservedEnsemblesDataThisLaunch = false

        let nsError = error as NSError
        let description = detailedErrorDescription(error)
        guard nsError.code == 205 || description.contains("storeUnregistered") else {
            return
        }
        storeUnregisteredBlockedThisLaunch = true

        let context = ModelContext(container.modelContainer)
        let projectCount = (try? context.fetchCount(FetchDescriptor<Project>())) ?? 0
        let folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
        let fileCount = (try? context.fetchCount(FetchDescriptor<TextFile>())) ?? 0
        let versionCount = (try? context.fetchCount(FetchDescriptor<Version>())) ?? 0
        let publicationCount = (try? context.fetchCount(FetchDescriptor<Publication>())) ?? 0
        let sceneCount = (try? context.fetchCount(FetchDescriptor<StoryScene>())) ?? 0
        let childCount = folderCount + fileCount + versionCount + publicationCount + sceneCount

        if isPartialEnsemblesStore(
            projectCount: projectCount,
            folderCount: folderCount,
            fileCount: fileCount,
            versionCount: versionCount,
            publicationCount: publicationCount,
            sceneCount: sceneCount
        ) {
            hasObservedPartialEnsemblesStoreThisLaunch = true
            Write_App.logErrorToFile("⚠️ [Ensembles] Store unregistered with partial local store (projects=\(projectCount), folders=\(folderCount), files=\(fileCount), versions=\(versionCount), publications=\(publicationCount), scenes=\(sceneCount))")
        } else {
            Write_App.logErrorToFile("⛔️ [Ensembles] Store unregistered; automatic reattach blocked projectCount=\(projectCount), childCount=\(childCount), seedPolicy=\(currentEnsemblesSeedPolicy)")
        }
        Write_App.logErrorToFile("⛔️ [Ensembles] Sync remains blocked for this launch to prevent a populated detached store from reseeding or merging with uncertain cloud identity. Preserve local data and diagnose before reattaching.")
    }

    private static func detailedNSErrorDescription(_ error: NSError, depth: Int = 0) -> String {
        let indent = String(repeating: "  ", count: depth)
        var parts: [String] = [
            "\(indent)\(error.localizedDescription) domain=\(error.domain) code=\(error.code)"
        ]

        if let ensembleError = error as? EnsembleError {
            parts[0] += " raw=\(ensembleError.rawValue) case=\(ensembleError)"
        }

        let filteredUserInfo = error.userInfo
            .filter { key, _ in key != NSUnderlyingErrorKey && key != NSDetailedErrorsKey }
            .map { key, value in "\(key)=\(value)" }
            .sorted()
        if !filteredUserInfo.isEmpty {
            parts.append("\(indent)userInfo={\(filteredUserInfo.joined(separator: ", "))}")
        }

        if let underlyingError = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("\(indent)underlying: \(detailedNSErrorDescription(underlyingError, depth: depth + 1))")
        }

        if let detailedErrors = error.userInfo[NSDetailedErrorsKey] as? [NSError], !detailedErrors.isEmpty {
            for detailedError in detailedErrors {
                parts.append("\(indent)detailed: \(detailedNSErrorDescription(detailedError, depth: depth + 1))")
            }
        }

        return parts.joined(separator: " | ")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(writeCoalescer)
                .environment(syncHealthMonitor)
                .task {
                    // Defer iCloud status check to avoid blocking app launch
                    try? await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
                    if Write_App.isLocalRecoveryModeEnabled {
                        Write_App.logToFile("🛟 [Write_App] Skipping CloudKit status check in Local Recovery Mode")
                    } else {
                        checkCloudKitStatus()
                    }

                    let needsInitialFollowerSync = UserDefaults.standard.bool(
                        forKey: Write_App.excludeLocalDataOnNextEnsemblesAttachKey
                    )
                    if Write_App.isUsingEnsemblesSync && (!Write_App.shouldAutoSyncEnsembles || needsInitialFollowerSync) {
                        await runManualEnsemblesSync(reason: "app launch")
                    }

                    // Configure PoetryFormService with model context for database access.
                    // Under Ensembles, this must be read-only at launch. Migrations/cleanup
                    // save in response to merged data and can abort active merge passes.
                    if Write_App.isUsingEnsemblesSync {
                        PoetryFormService.shared.configureWithContext(sharedModelContainer.mainContext, runMigrations: false)
                    } else if Write_App.initialEnsemblesImportUnavailable {
                        Write_App.logToFile("⏸️ [Ensembles] Skipping PoetryFormService migrations while initial sync import is unavailable")
                        PoetryFormService.shared.configureWithContext(sharedModelContainer.mainContext, runMigrations: false)
                    } else if await waitForEnsemblesStartupWritesIfNeeded(reason: "poetry form migration") {
                        PoetryFormService.shared.configureWithContext(sharedModelContainer.mainContext)
                    }
                }
        }
        .modelContainer(sharedModelContainer)
        .commands {
            // Remove menus we don't need
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .sidebar) { }
            
            // Add Open WSP File to File menu
            CommandGroup(after: .newItem) {
                Button("Open WSP File...") {
                    NotificationCenter.default.post(name: .writingShedProShowImportPicker, object: nil)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            
            // Replace default Help content with our User Guide
            CommandGroup(replacing: .help) {
                Button(NSLocalizedString("menu.help.userGuide", comment: "User Guide")) {
                    NotificationCenter.default.post(
                        name: GuideNavigationService.openGuideSectionNotification,
                        object: nil,
                        userInfo: nil
                    )
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }
    }

    private func runManualEnsemblesSync(reason: String) async {
        guard let container = Write_App.activeEnsemblesContainer else { return }
        guard !Write_App.storeUnregisteredBlockedThisLaunch,
              !Write_App.partialStoreBlockedThisLaunch else {
            syncHealthMonitor.recordExportFailure(isBlocking: true)
            Write_App.logErrorToFile("⛔️ [Ensembles] Manual sync blocked by sync quarantine (reason=\(reason))")
            return
        }

        guard await waitForEnsemblesIdleBeforeManualSync(container, reason: reason) else {
            return
        }

        Write_App.logToFile("🔄 [Ensembles] Manual sync started (reason=\(reason), isAttached=\(container.isAttached), activity=\(String(describing: container.currentActivity)))")
        let storeHadData = Write_App.recordFirstEnsemblesDataAvailableIfNeeded(
            modelContainer: container.modelContainer,
            reason: "\(reason) preflight"
        )
        do {
            try await container.sync(options: Write_App.ensemblesSyncOptions(storeHasData: storeHadData))
            let storeHasData = Write_App.recordFirstEnsemblesDataAvailableIfNeeded(
                modelContainer: container.modelContainer,
                reason: reason
            )
            guard storeHasData else {
                syncHealthMonitor.recordExportFailure(isBlocking: false)
                Write_App.logToFile("⚠️ [Ensembles] Manual sync completed but local store is still empty (reason=\(reason), isAttached=\(container.isAttached), activity=\(String(describing: container.currentActivity)))")
                return
            }

            Write_App.recordFirstSuccessfulEnsemblesSyncThisLaunch(reason: reason)
            syncHealthMonitor.recordExportSuccess()
            NotificationCenter.default.post(name: .writingShedProSyncDidUpdateLocalData, object: nil)
            Write_App.logToFile("✅ [Ensembles] Manual sync completed (reason=\(reason), hadLocalData=\(storeHadData), isAttached=\(container.isAttached), activity=\(String(describing: container.currentActivity)))")
        } catch {
            syncHealthMonitor.recordExportFailure(isBlocking: false)
            Write_App.logErrorToFile("❌ [Ensembles] Manual sync failed (reason=\(reason)): \(Write_App.detailedErrorDescription(error))")
        }
    }

    private func waitForEnsemblesIdleBeforeManualSync(_ container: SwiftDataEnsembleContainer, reason: String) async -> Bool {
        guard container.isAttached else {
            Write_App.logToFile("⚠️ [Ensembles] Skipping manual sync while detached (reason=\(reason), activity=\(String(describing: container.currentActivity)))")
            return false
        }

        let maxWaitSeconds = 60
        for second in 0..<maxWaitSeconds {
            let activity = String(describing: container.currentActivity)
            if container.isAttached && activity.lowercased() == "none" {
                return true
            }

            #if DEBUG
            if second == 0 || second % 5 == 0 {
                print("⏳ [Write_App] Waiting for Ensembles to become idle before manual sync reason=\(reason) attached=\(container.isAttached) activity=\(activity)")
            }
            #endif
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        Write_App.logToFile("⚠️ [Ensembles] Skipping manual sync because Ensembles stayed busy (reason=\(reason), isAttached=\(container.isAttached), activity=\(String(describing: container.currentActivity)))")
        return false
    }

    static func recordFirstSuccessfulEnsemblesSyncThisLaunch(reason: String) {
        LargeStoreRecoveryPolicy.recordSyncSuccess(defaults: .standard)
        if storeUnregisteredBlockedThisLaunch {
            storeUnregisteredBlockedThisLaunch = false
            logToFile("✅ [Ensembles] Cleared recovered store-unregistered block after successful sync (reason=\(reason))")
        }
        guard !hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch else { return }
        hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = true
        if UserDefaults.standard.bool(forKey: sourceReseedPendingKey) {
            UserDefaults.standard.removeObject(forKey: sourceReseedPendingKey)
            UserDefaults.standard.removeObject(forKey: verifiedSourceCountsKey)
            logToFile("✅ [Ensembles] Cleared one-time verified source fingerprint after successful V5 sync")
        }
        logToFile("✅ [Ensembles] First successful sync completed this launch (reason=\(reason))")
        NotificationCenter.default.post(name: .writingShedProSyncDidUpdateLocalData, object: nil)
    }

    @MainActor
    private static func canTreatAttachedIdleStoreAsStable(modelContainer: ModelContainer, reason: String) -> Bool {
        guard !detectCatastrophicEmptyStoreAfterMerge(modelContainer: modelContainer, reason: reason) else {
            return false
        }

        let context = ModelContext(modelContainer)
        let projectCount = (try? context.fetchCount(FetchDescriptor<Project>())) ?? 0
        let folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
        let fileCount = (try? context.fetchCount(FetchDescriptor<TextFile>())) ?? 0
        let versionCount = (try? context.fetchCount(FetchDescriptor<Version>())) ?? 0
        let publicationCount = (try? context.fetchCount(FetchDescriptor<Publication>())) ?? 0
        let sceneCount = (try? context.fetchCount(FetchDescriptor<StoryScene>())) ?? 0
        let childCount = folderCount + fileCount + versionCount + publicationCount + sceneCount

        if isPartialEnsemblesStore(
            projectCount: projectCount,
            folderCount: folderCount,
            fileCount: fileCount,
            versionCount: versionCount,
            publicationCount: publicationCount,
            sceneCount: sceneCount
        ) {
            hasObservedPartialEnsemblesStoreThisLaunch = true
            logToFile("⚠️ [Ensembles] Refusing first-sync success for partial store reason=\(reason) projects=\(projectCount) folders=\(folderCount) files=\(fileCount) versions=\(versionCount) publications=\(publicationCount) scenes=\(sceneCount)")
            return false
        }

        return true
    }

    @MainActor
    private static func detectCatastrophicEmptyStoreAfterMerge(
        modelContainer: ModelContainer,
        reason: String
    ) -> Bool {
        guard hasObservedEnsemblesDataThisLaunch else {
            return false
        }

        let context = ModelContext(modelContainer)
        let projectCount = (try? context.fetchCount(FetchDescriptor<Project>())) ?? 0
        let folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
        let fileCount = (try? context.fetchCount(FetchDescriptor<TextFile>())) ?? 0
        let versionCount = (try? context.fetchCount(FetchDescriptor<Version>())) ?? 0
        let publicationCount = (try? context.fetchCount(FetchDescriptor<Publication>())) ?? 0
        let styleSheetCount = (try? context.fetchCount(FetchDescriptor<StyleSheet>())) ?? 0
        let totalCount = projectCount + folderCount + fileCount + versionCount + publicationCount + styleSheetCount

        guard totalCount == 0 else {
            return false
        }

        hasObservedCatastrophicEmptyEnsemblesStoreThisLaunch = true
        hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = false
        logErrorToFile("🛑 [Ensembles] Catastrophic populated-to-empty store transition detected after \(reason); refusing sync-success state")
        return true
    }

    @MainActor
    private static func recordAutoSyncSuccessAfterIdle(_ ensemblesContainer: SwiftDataEnsembleContainer, reason: String) async {
        guard !hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch else { return }

        for second in 0..<30 {
            let activity = String(describing: ensemblesContainer.currentActivity)
            if ensemblesContainer.isAttached && activity.lowercased() == "none" {
                guard canTreatAttachedIdleStoreAsStable(modelContainer: ensemblesContainer.modelContainer, reason: reason) else { return }
                recordFirstSuccessfulEnsemblesSyncThisLaunch(reason: reason)
                return
            }

            #if DEBUG
            if second == 0 || second % 5 == 0 {
                print("⏳ [Ensembles] Merge saved; waiting for idle before first-sync unlock attached=\(ensemblesContainer.isAttached) activity=\(activity)")
            }
            #endif
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        Write_App.logToFile("⚠️ [Ensembles] Merge saved but sync did not become idle before first-sync unlock attached=\(ensemblesContainer.isAttached) activity=\(String(describing: ensemblesContainer.currentActivity))")
    }

    static func recordFirstEnsemblesDataAvailableIfNeeded(modelContainer: ModelContainer, reason: String) -> Bool {
        guard activeEnsemblesContainer != nil else { return false }
        let hadAlreadyObservedData = hasObservedEnsemblesDataThisLaunch

        let context = ModelContext(modelContainer)
        let projectCount = (try? context.fetchCount(FetchDescriptor<Project>())) ?? 0
        let folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
        let fileCount = (try? context.fetchCount(FetchDescriptor<TextFile>())) ?? 0
        let versionCount = (try? context.fetchCount(FetchDescriptor<Version>())) ?? 0
        let publicationCount = (try? context.fetchCount(FetchDescriptor<Publication>())) ?? 0
        let sceneCount = (try? context.fetchCount(FetchDescriptor<StoryScene>())) ?? 0

        let childCount = folderCount + fileCount + versionCount + publicationCount + sceneCount
        if isPartialEnsemblesStore(
            projectCount: projectCount,
            folderCount: folderCount,
            fileCount: fileCount,
            versionCount: versionCount,
            publicationCount: publicationCount,
            sceneCount: sceneCount
        ) {
            hasObservedEnsemblesDataThisLaunch = false
            hasObservedPartialEnsemblesStoreThisLaunch = true
            logToFile("⚠️ [Ensembles] Partial store observed but not accepted as synced data (reason=\(reason), projects=\(projectCount), folders=\(folderCount), files=\(fileCount), versions=\(versionCount), publications=\(publicationCount), scenes=\(sceneCount))")
            schedulePartialStoreQuarantineIfNeeded(modelContainer: modelContainer)
            return false
        }

        guard projectCount > 0 else {
            return false
        }

        hasObservedEnsemblesDataThisLaunch = true
        if UserDefaults.standard.bool(forKey: excludeLocalDataOnNextEnsemblesAttachKey) {
            UserDefaults.standard.removeObject(forKey: excludeLocalDataOnNextEnsemblesAttachKey)
            logToFile("✅ [Ensembles] Fresh-follower seed policy cleared after synced project data was observed")
        }
        if !hadAlreadyObservedData {
            logToFile("✅ [Ensembles] Synced data observed locally (reason=\(reason), projects=\(projectCount), folders=\(folderCount), files=\(fileCount), versions=\(versionCount), publications=\(publicationCount), scenes=\(sceneCount))")
        }
        return true
    }

    @MainActor
    private static func schedulePartialStoreQuarantineIfNeeded(modelContainer: ModelContainer) {
        guard partialStoreQuarantineTask == nil,
              !partialStoreBlockedThisLaunch,
              let ensemblesContainer = activeEnsemblesContainer else {
            return
        }

        partialStoreQuarantineTask = Task { @MainActor in
            defer { partialStoreQuarantineTask = nil }
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled,
                  activeEnsemblesContainer === ensemblesContainer,
                  ensemblesContainer.isAttached,
                  String(describing: ensemblesContainer.currentActivity).lowercased() == "none" else {
                return
            }

            let context = ModelContext(modelContainer)
            let projectCount = (try? context.fetchCount(FetchDescriptor<Project>())) ?? 0
            let folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
            let fileCount = (try? context.fetchCount(FetchDescriptor<TextFile>())) ?? 0
            let versionCount = (try? context.fetchCount(FetchDescriptor<Version>())) ?? 0
            let publicationCount = (try? context.fetchCount(FetchDescriptor<Publication>())) ?? 0
            let sceneCount = (try? context.fetchCount(FetchDescriptor<StoryScene>())) ?? 0
            guard isPartialEnsemblesStore(
                projectCount: projectCount,
                folderCount: folderCount,
                fileCount: fileCount,
                versionCount: versionCount,
                publicationCount: publicationCount,
                sceneCount: sceneCount
            ) else {
                return
            }

            partialStoreBlockedThisLaunch = true
            hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch = false
            hasObservedEnsemblesDataThisLaunch = false
            UserDefaults.standard.set(true, forKey: localRecoveryModeOnNextLaunchKey)
            pendingLocalChangeSyncTask?.cancel()
            logErrorToFile("🛑 [Ensembles] Persistent partial store quarantined after 30 seconds attached and idle; Local Recovery Mode enabled for next launch (projects=\(projectCount), folders=\(folderCount), files=\(fileCount), versions=\(versionCount), publications=\(publicationCount), scenes=\(sceneCount))")

            do {
                try await ensemblesContainer.detach()
                logErrorToFile("🛑 [Ensembles] Detached quarantined partial store to prevent further synchronization")
            } catch {
                logErrorToFile("❌ [Ensembles] Failed to detach quarantined partial store: \(detailedErrorDescription(error))")
            }
        }
    }

    private static func isPartialEnsemblesStore(
        projectCount: Int,
        folderCount: Int,
        fileCount: Int,
        versionCount: Int,
        publicationCount: Int,
        sceneCount: Int
    ) -> Bool {
        let childCount = folderCount + fileCount + versionCount + publicationCount + sceneCount
        if projectCount == 0 {
            return childCount > 0
        }
        if folderCount == 0 {
            return true
        }
        if fileCount >= 10 && versionCount * 10 < fileCount {
            return true
        }
        return projectCount > 1 && fileCount == 0 && versionCount == 0 && publicationCount == 0
    }

    static func isInEnsemblesMergeSaveCooldown() -> Bool {
        guard let ensemblesMergeSaveCooldownUntil else { return false }
        if ensemblesMergeSaveCooldownUntil > Date() {
            return true
        }
        self.ensemblesMergeSaveCooldownUntil = nil
        return false
    }

    static func deferLocalSavesForEnsemblesMerge(reason: String, duration: TimeInterval) {
        let cooldownUntil = Date().addingTimeInterval(duration)
        if let existingCooldown = ensemblesMergeSaveCooldownUntil,
           existingCooldown >= cooldownUntil {
            return
        }

        ensemblesMergeSaveCooldownUntil = cooldownUntil
        logToFile("⏳ [EnsemblesSaveGate] Deferring local saves for \(Int(duration))s after Ensembles merge activity reason=\(reason)")
    }

    static func deferLocalSavesIfMergeConflict(_ error: Error) {
        let nsError = error as NSError
        let description = detailedErrorDescription(error)
        guard nsError.code == 207 || description.contains("saveOccurredDuringMerge") else { return }
        ensemblesMergeConflictCooldownUntil = Date().addingTimeInterval(ensemblesMergeConflictSaveCooldown)
        deferLocalSavesForEnsemblesMerge(
            reason: "saveOccurredDuringMerge",
            duration: ensemblesMergeConflictSaveCooldown
        )
    }

    static func isInEnsemblesMergeConflictCooldown() -> Bool {
        guard let ensemblesMergeConflictCooldownUntil else { return false }
        if ensemblesMergeConflictCooldownUntil > Date() {
            return true
        }
        self.ensemblesMergeConflictCooldownUntil = nil
        return false
    }

    @MainActor
    static func scheduleEnsemblesSyncAfterLocalSave(reason: String) {
        scheduleControlledEnsemblesSync(reason: "local save: \(reason)")
    }

    @MainActor
    static func scheduleControlledEnsemblesSync(reason: String) {
        // Auto-sync observes store saves itself. Calling sync() as an additional
        // nudge can overlap an automatic merge and cause CDE error 206/207.
        guard !storeUnregisteredBlockedThisLaunch,
              !partialStoreBlockedThisLaunch,
              !shouldAutoSyncEnsembles,
              let ensemblesContainer = activeEnsemblesContainer else {
            return
        }

        pendingLocalChangeSyncTask?.cancel()
        pendingLocalChangeSyncTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await runControlledEnsemblesSync(ensemblesContainer, reason: reason)
        }
    }

    @MainActor
    @discardableResult
    static func performControlledEnsemblesSync(reason: String) async -> Bool {
        guard let ensemblesContainer = activeEnsemblesContainer else {
            return false
        }
        return await runControlledEnsemblesSync(ensemblesContainer, reason: reason)
    }

    @MainActor
    private static func runControlledEnsemblesSync(
        _ ensemblesContainer: SwiftDataEnsembleContainer,
        reason: String
    ) async -> Bool {
        guard !storeUnregisteredBlockedThisLaunch, !partialStoreBlockedThisLaunch else { return false }
        guard !localChangeSyncInProgress else { return false }
        guard ensemblesContainer.isAttached else { return false }

        localChangeSyncInProgress = true
        defer { localChangeSyncInProgress = false }

        for _ in 0..<15 {
            guard !Task.isCancelled else { return false }
            let activity = String(describing: ensemblesContainer.currentActivity)
            if activity.lowercased() == "none" {
                let storeHasData = recordFirstEnsemblesDataAvailableIfNeeded(
                    modelContainer: ensemblesContainer.modelContainer,
                    reason: "\(reason) preflight"
                )
                let options = ensemblesSyncOptions(storeHasData: storeHasData)
                logToFile("🔄 [Ensembles] Controlled sync started (reason=\(reason), suppressRebase=\(options.contains(.suppressRebase)), attached=\(ensemblesContainer.isAttached))")
                do {
                    try await ensemblesContainer.sync(options: options)
                    recordFirstSuccessfulEnsemblesSyncThisLaunch(reason: reason)
                    NotificationCenter.default.post(name: .writingShedProSyncDidUpdateLocalData, object: nil)
                    logToFile("✅ [Ensembles] Controlled sync completed (reason=\(reason))")
                    return true
                } catch {
                    logErrorToFile("❌ [Ensembles] Controlled sync failed (reason=\(reason)): \(detailedErrorDescription(error))")
                    return false
                }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        logToFile("⚠️ [Ensembles] Controlled sync skipped because Ensembles stayed busy (reason=\(reason), attached=\(ensemblesContainer.isAttached), activity=\(String(describing: ensemblesContainer.currentActivity)))")
        return false
    }

    static func canProceedWithStartupMaintenanceAfterIdle(modelContainer: ModelContainer, reason: String) -> Bool {
        guard let ensemblesContainer = activeEnsemblesContainer else { return true }
        let activity = String(describing: ensemblesContainer.currentActivity)
        guard ensemblesContainer.isAttached,
              activity.lowercased() == "none",
              !EnsemblesSaveGate.isInStartupAttachGracePeriod() else {
            return false
        }

        guard recordFirstEnsemblesDataAvailableIfNeeded(
            modelContainer: modelContainer,
            reason: "\(reason) attached idle store populated"
        ) else {
            return false
        }

        logToFile("ℹ️ [Ensembles] Attached idle populated store observed without treating it as sync success (reason=\(reason))")
        return true
    }

    private func waitForEnsemblesStartupWritesIfNeeded(reason: String) async -> Bool {
        guard let ensemblesContainer = Write_App.activeEnsemblesContainer else { return true }

        let maxWaitSeconds = 60
        for second in 0..<maxWaitSeconds {
            let activity = String(describing: ensemblesContainer.currentActivity)
            if Write_App.hasCompletedFirstSuccessfulEnsemblesSyncThisLaunch {
                return true
            }

            if Write_App.canProceedWithStartupMaintenanceAfterIdle(
                modelContainer: sharedModelContainer,
                reason: reason
            ) {
                return true
            }

            _ = Write_App.recordFirstEnsemblesDataAvailableIfNeeded(
                modelContainer: sharedModelContainer,
                reason: "\(reason) store populated"
            )

            #if DEBUG
            if second == 0 || second % 5 == 0 {
                print("⏳ [Write_App] Waiting for first successful Ensembles sync before \(reason)... attached=\(ensemblesContainer.isAttached) activity=\(activity)")
            }
            #endif
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        #if DEBUG
        let activity = String(describing: ensemblesContainer.currentActivity)
        print("⚠️ [Write_App] Skipping \(reason); first successful Ensembles sync did not complete after \(maxWaitSeconds)s attached=\(ensemblesContainer.isAttached) activity=\(activity)")
        #endif
        return false
    }
    
    private func checkCloudKitStatus() {
        // Check iCloud account status
        CKContainer.default().accountStatus { status, error in
            let statusMsg: String
            switch status {
            case .available:
                statusMsg = "✅ iCloud account available"
                checkContainerStatus()
            case .noAccount:
                statusMsg = "❌ No iCloud account signed in"
            case .restricted:
                statusMsg = "⚠️ iCloud restricted (parental controls?)"
            case .couldNotDetermine:
                statusMsg = "❓ Could not determine iCloud status"
            case .temporarilyUnavailable:
                statusMsg = "⏳ iCloud temporarily unavailable"
            @unknown default:
                statusMsg = "❓ Unknown iCloud status"
            }
            #if DEBUG
            print(statusMsg)
            #endif
            Write_App.logToFile(statusMsg)
            
            if let error = error {
                let errorMsg = "❌ Error checking account: \(error.localizedDescription)"
                #if DEBUG
                print(errorMsg)
                #endif
                Write_App.logToFile(errorMsg)
            }
        }
    }
    
    private func checkContainerStatus() {
        let container = CKContainer(identifier: "iCloud.com.appworks.writingshedpro")
        
        container.accountStatus { status, error in
            if status == .available {
                #if DEBUG
                print("✅ CloudKit container accessible")
                #endif
                Write_App.logToFile("✅ CloudKit container accessible")
                
                // Try to access the private database
                container.privateCloudDatabase.fetchAllRecordZones { zones, error in
                    if let zones = zones {
                        let zoneNames = zones
                            .map { $0.zoneID.zoneName }
                            .sorted()
                            .joined(separator: ", ")
                        let zoneMsg = "✅ Private database accessible, zones: \(zones.count) [\(zoneNames)]"
                        #if DEBUG
                        print(zoneMsg)
                        #endif
                        Write_App.logToFile(zoneMsg)
                    }
                    if let error = error {
                        let errorMsg = "❌ Error fetching zones: \(error.localizedDescription)"
                        #if DEBUG
                        print(errorMsg)
                        #endif
                        Write_App.logToFile(errorMsg)
                    }
                }
            } else {
                let statusMsg = "❌ CloudKit container not accessible: \(status)"
                #if DEBUG
                print(statusMsg)
                #endif
                Write_App.logToFile(statusMsg)
            }
            if let error = error {
                let errorMsg = "❌ Container error: \(error.localizedDescription)"
                #if DEBUG
                print(errorMsg)
                #endif
                Write_App.logToFile(errorMsg)
            }
        }
    }
    
    
    /// Log messages to a file in the app's documents directory for TestFlight diagnostics
    static func logToFile(_ message: String) {
        guard let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        
        let logFileURL = documentsDirectory.appendingPathComponent("CloudKitDiagnostics.log")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let timestamp = formatter.string(from: Date())
        let logEntry = "[\(timestamp)] \(message)\n"
        
        if FileManager.default.fileExists(atPath: logFileURL.path) {
            // Append to existing file
            if let fileHandle = FileHandle(forWritingAtPath: logFileURL.path) {
                fileHandle.seekToEndOfFile()
                if let data = logEntry.data(using: .utf8) {
                    fileHandle.write(data)
                }
                fileHandle.closeFile()
            }
        } else {
            // Create new file
            try? logEntry.write(to: logFileURL, atomically: true, encoding: .utf8)
        }
    }
    
    /// Static helper to log errors during initialization
    static func logErrorToFile(_ message: String) {
        guard let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        
        let logFileURL = documentsDirectory.appendingPathComponent("CloudKitDiagnostics.log")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let timestamp = formatter.string(from: Date())
        let logEntry = "[\(timestamp)] \(message)\n"
        
        if FileManager.default.fileExists(atPath: logFileURL.path) {
            if let fileHandle = FileHandle(forWritingAtPath: logFileURL.path) {
                fileHandle.seekToEndOfFile()
                if let data = logEntry.data(using: .utf8) {
                    fileHandle.write(data)
                }
                fileHandle.closeFile()
            }
        } else {
            try? logEntry.write(to: logFileURL, atomically: true, encoding: .utf8)
        }
    }
    
}
