//
//  ContentViewState.swift
//  Writing Shed Pro
//
//  Consolidated state management for ContentView to improve compilation performance
//

import SwiftUI
import Observation

enum ImportPickerKind {
    case writing
}

struct ProjectContentRoute: Hashable {
    let projectID: UUID
    let presentationID: UUID

    init(projectID: UUID, presentationID: UUID = UUID()) {
        self.projectID = projectID
        self.presentationID = presentationID
    }
}

@MainActor
@Observable
final class ContentViewState {
    private static let hideAllProjectsKey = "hideAllProjectsForDemos"
    private static let hiddenProjectIDsKey = "hiddenProjectIDsForDemos"
    private static let autoOpenLastProjectOnLaunchKey = "autoOpenLastProjectOnLaunch"
    private static let lastOpenedProjectIDKey = "lastOpenedProjectID"

    // Navigation
    var navigationPath = NavigationPath()
    
    // UI State
    var showAddProject = false
    var showManageStyles = false
    var showSettings = false  // Settings sheet
    var showPublicationHistory = false
    var isImporting = false
    var importPickerKind: ImportPickerKind?
    var scrivenerImportDraft: ScrivenerProjectDraft?
    var showImportError = false
    var importErrorMessage = ""
    var showOnboarding = false
    var showOnboardingEditorIntro = false
    
    // Sort order - stored property that syncs with UserDefaults for persistence
    private static let sortOrderKey = "projectSortOrder"
    private(set) var hasStoredSortOrder: Bool
    var selectedSortOrder: SortOrder {
        didSet {
            UserDefaults.standard.set(selectedSortOrder.rawValue, forKey: Self.sortOrderKey)
        }
    }
    
    var editMode: EditMode = .inactive
    
    // Settings menu sheets
    var showAbout = false
    var projectForPageSetup: Project? // Tracks which project's page setup to show
    var showContactSupport = false
    var showSupportMessages = false
    var showNewSupportMessagesAlert = false
    var hasCompletedSupportMessageCheck = false
    var pendingSupportMessageAlertVersions: [String: TimeInterval] = [:]
    
    // Help & Manual
    var showHTMLManual = false
    var htmlManualSection: String? = nil  // Anchor to scroll to in the HTML guide

    // Demo mode
    private(set) var hiddenProjectIDs: Set<UUID> {
        didSet {
            let encoded = hiddenProjectIDs.map(\.uuidString)
            UserDefaults.standard.set(encoded, forKey: Self.hiddenProjectIDsKey)
            // Keep legacy key in sync so old flows don't regress.
            UserDefaults.standard.set(!hiddenProjectIDs.isEmpty, forKey: Self.hideAllProjectsKey)
        }
    }

    var hideAllProjects: Bool {
        !hiddenProjectIDs.isEmpty
    }

    static var hiddenProjectIDsForDiagnostics: [UUID] {
        guard let storedHiddenIDs = UserDefaults.standard.array(forKey: hiddenProjectIDsKey) as? [String] else {
            return []
        }
        return storedHiddenIDs.compactMap(UUID.init(uuidString:))
    }

    var autoOpenLastProjectOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(autoOpenLastProjectOnLaunch, forKey: Self.autoOpenLastProjectOnLaunchKey)
        }
    }

    var lastOpenedProjectID: UUID? {
        didSet {
            if let lastOpenedProjectID {
                UserDefaults.standard.set(lastOpenedProjectID.uuidString, forKey: Self.lastOpenedProjectIDKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.lastOpenedProjectIDKey)
            }
        }
    }

    
    // Debug
    var showSyncDiagnostics = false
    
    // Store
    var showStore = false
    
    // Appearance preferences
    var appearancePreferences = AppearancePreferences.shared
    
    // Poetry preferences (observed for UI updates)
    var poetryPreferences = PoetryPreferences.shared
    
    init() {
        // Load saved sort order from UserDefaults
        if let rawValue = UserDefaults.standard.string(forKey: Self.sortOrderKey),
           let order = SortOrder(rawValue: rawValue) {
            self.selectedSortOrder = order
            self.hasStoredSortOrder = true
        } else {
            self.selectedSortOrder = .byName
            self.hasStoredSortOrder = false
        }

        if let storedHiddenIDs = UserDefaults.standard.array(forKey: Self.hiddenProjectIDsKey) as? [String] {
            self.hiddenProjectIDs = Set(storedHiddenIDs.compactMap(UUID.init(uuidString:)))
        } else {
            self.hiddenProjectIDs = []
        }

        self.autoOpenLastProjectOnLaunch = UserDefaults.standard.bool(forKey: Self.autoOpenLastProjectOnLaunchKey)
        if let storedProjectID = UserDefaults.standard.string(forKey: Self.lastOpenedProjectIDKey),
           let projectID = UUID(uuidString: storedProjectID) {
            self.lastOpenedProjectID = projectID
        } else {
            self.lastOpenedProjectID = nil
        }
    }

    func rememberOpenedProject(_ project: Project) {
        lastOpenedProjectID = project.id
    }

    func showProject(_ project: Project, rememberForResume: Bool = true) {
        // Reset first so reopening the same project always pushes a fresh route.
        navigationPath = NavigationPath()

        var newPath = NavigationPath()
        newPath.append(project)
        navigationPath = newPath

        if rememberForResume {
            rememberOpenedProject(project)
        }
    }

    func showProjectAndFile(_ project: Project, file: TextFile) {
        navigationPath = NavigationPath()

        var newPath = NavigationPath()
        newPath.append(project)
        newPath.append(file)
        navigationPath = newPath

        rememberOpenedProject(project)
    }

    func showProjectContent(_ project: Project) {
        navigationPath = NavigationPath()

        var newPath = NavigationPath()
        newPath.append(project)
        newPath.append(ProjectContentRoute(projectID: project.id))
        navigationPath = newPath
    }

    func hideExistingProjects(from projects: [Project], excluding projectIDToKeepVisible: UUID? = nil) {
        hiddenProjectIDs = Set(projects.filter { project in
            !project.isTrashed && project.id != projectIDToKeepVisible
        }.map(\.id))
    }

    func showAllProjects() {
        hiddenProjectIDs.removeAll()
    }

    func toggleProjectVisibilityMode(using projects: [Project], keepingProjectVisible projectIDToKeepVisible: UUID? = nil) {
        if hideAllProjects {
            showAllProjects()
        } else {
            hideExistingProjects(from: projects, excluding: projectIDToKeepVisible)
        }
    }

    func isProjectHidden(_ projectID: UUID) -> Bool {
        hiddenProjectIDs.contains(projectID)
    }
}
