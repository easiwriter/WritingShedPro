import SwiftUI
import SwiftData

/// ProjectTrashBinView: Shows deleted projects with Put Back and Permanent Delete options.
struct ProjectTrashBinView: View {
    @Query(filter: #Predicate<Project> { $0.isTrashed == true }, sort: \Project.deletedDate, order: .reverse)
    private var trashedProjects: [Project]
    @Query(filter: #Predicate<Journal> { $0.isTrashed == true }, sort: \Journal.deletedDate, order: .reverse)
    private var trashedJournals: [Journal]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItemIDs: Set<String> = []
    @State private var showPutBackConfirmation = false
    @State private var showPermanentDeleteConfirmation = false
    @State private var showDeleteError = false
    @State private var deleteErrorTitle = NSLocalizedString("project.deleteForever.saveFailed.title", comment: "Delete failed")
    @State private var deleteErrorMessage = ""
    @State private var projectsToPutBack: [Project] = []
    @State private var projectsToDelete: [Project] = []
    @State private var journalsToPutBack: [Journal] = []
    @State private var journalsToDelete: [Journal] = []

    var body: some View {
        NavigationStack {
            Group {
                if trashedProjects.isEmpty && trashedJournals.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "trash")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text(NSLocalizedString("projectTrash.empty", comment: "No deleted projects"))
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                } else {
                    List(selection: $selectedItemIDs) {
                        ForEach(trashedProjects) { project in
                            HStack {
                                Text(project.name ?? NSLocalizedString("projectItem.untitledProject", comment: "Untitled project"))
                                Spacer()
                                if let deletedDate = project.deletedDate {
                                    Text(deletedDate, style: .date)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .tag(projectSelectionID(project))
                        }
                        ForEach(trashedJournals) { journal in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(journal.name)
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
                                if let deletedDate = journal.deletedDate {
                                    Text(deletedDate, style: .date)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .tag(journalSelectionID(journal))
                        }
                    }
                }
            }
            .navigationTitle(NSLocalizedString("projectTrash.title", comment: "Deleted Projects"))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(NSLocalizedString("button.done", comment: "Done")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !selectedItemIDs.isEmpty {
                        Button(NSLocalizedString("projectTrash.putBack", comment: "Put Back")) {
                            projectsToPutBack = trashedProjects.filter {
                                selectedItemIDs.contains(projectSelectionID($0))
                            }
                            journalsToPutBack = trashedJournals.filter {
                                selectedItemIDs.contains(journalSelectionID($0))
                            }
                            showPutBackConfirmation = true
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !selectedItemIDs.isEmpty {
                        Button(NSLocalizedString("projectTrash.deleteForever", comment: "Delete Forever"), role: .destructive) {
                            projectsToDelete = trashedProjects.filter {
                                selectedItemIDs.contains(projectSelectionID($0))
                            }
                            journalsToDelete = trashedJournals.filter {
                                selectedItemIDs.contains(journalSelectionID($0))
                            }
                            showPermanentDeleteConfirmation = true
                        }
                    }
                }
            }
            .alert(NSLocalizedString("projectTrash.putBackConfirm", comment: "Restore selected projects?"), isPresented: $showPutBackConfirmation) {
                Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {}
                Button(NSLocalizedString("projectTrash.putBack", comment: "Put Back")) {
                    for project in projectsToPutBack {
                        DeduplicationService.restoreProjectFamily(project, context: modelContext)
                    }
                    for journal in journalsToPutBack {
                        journal.isTrashed = false
                        journal.deletedDate = nil
                        journal.modifiedDate = Date()
                    }
                    WriteCoalescer.shared?.requestSave(reason: "project-trash-restore")
                    WriteCoalescer.shared?.flush()
                    selectedItemIDs.removeAll()
                }
            }
            .alert(NSLocalizedString("projectTrash.deleteForeverConfirm", comment: "Permanently delete selected projects?"), isPresented: $showPermanentDeleteConfirmation) {
                Button(NSLocalizedString("button.cancel", comment: "Cancel"), role: .cancel) {}
                Button(NSLocalizedString("projectTrash.deleteForever", comment: "Delete Forever"), role: .destructive) {
                    guard canPermanentlyDeleteFromTrash() else { return }
                    for project in projectsToDelete {
                        DeduplicationService.permanentlyDeleteProjectFamily(project, context: modelContext)
                    }
                    for journal in journalsToDelete {
                        modelContext.delete(journal)
                    }
                    do {
                        try WriteCoalescer.shared.requestSaveAndFlush(reason: "project-trash-bin-delete")
                    } catch {
                        showDeleteSaveError(error)
                        return
                    }
                    selectedItemIDs.removeAll()
                }
            }
            .alert(deleteErrorTitle, isPresented: $showDeleteError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(deleteErrorMessage)
            }
        }
    }

    private func canPermanentlyDeleteFromTrash() -> Bool {
        let reason = "project-trash-bin-delete"
        guard let ensemblesContainer = Write_App.activeEnsemblesContainer,
              !EnsemblesSaveGate.canSaveNow(reason: reason) else {
            return true
        }

        let error = EnsemblesSaveGateError.syncBusy(
            reason: reason,
            attached: ensemblesContainer.isAttached,
            activity: String(describing: ensemblesContainer.currentActivity)
        )
        showDeleteSaveError(error)
        return false
    }

    private func projectSelectionID(_ project: Project) -> String {
        "project:\(project.id.uuidString)"
    }

    private func journalSelectionID(_ journal: Journal) -> String {
        "journal:\(journal.id.uuidString)"
    }

    private func showDeleteSaveError(_ error: Error) {
        if case EnsemblesSaveGateError.syncBusy = error {
            deleteErrorTitle = NSLocalizedString("projectTrash.deleteDeferred.title", comment: "Delete deferred title")
            deleteErrorMessage = NSLocalizedString("projectTrash.deleteDeferred.message", comment: "Delete deferred message")
            showDeleteError = true
            return
        }

        deleteErrorTitle = NSLocalizedString("project.deleteForever.saveFailed.title", comment: "Delete failed")
        deleteErrorMessage = String(
            format: NSLocalizedString("project.deleteForever.saveFailed.message", comment: "Delete failed message"),
            error.localizedDescription
        )
        showDeleteError = true
    }
}


