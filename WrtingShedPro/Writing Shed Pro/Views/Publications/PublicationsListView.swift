//
//  PublicationsListView.swift
//  Writing Shed Pro
//
//  Feature 008b Phase 2: Publications Management UI
//

import SwiftUI
import SwiftData

struct PublicationsListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Publication.name) private var publications: [Publication]
    
    let project: Project
    let publicationType: PublicationType? // nil = show all, non-nil = filter by type
    
    @State private var showingAddSheet = false
    @State private var selectedPublication: Publication?
    @Environment(\.editMode) private var editMode
    @State private var selectedPublicationIDs: Set<UUID> = []
    @State private var showDeleteConfirmation = false
    @State private var publicationsToDelete: [Publication] = []
    @State private var showDeleteError = false
    @State private var deleteErrorMessage = ""
    
    // Filter publications by type and project
    private var filteredPublications: [Publication] {
        let projectID: UUID = project.id
        return publications.filter { (publication: Publication) -> Bool in
            // Check project match
            let projectMatches: Bool = publication.projectId == projectID || publication.project?.id == projectID
            
            // Check type match (if filter specified)
            let typeMatches: Bool = publicationType == nil || publication.publicationType == publicationType
            
            return projectMatches && typeMatches
        }
    }
    
    private var isEditMode: Bool {
        editMode?.wrappedValue == .active
    }
    
    private var selectedPublications: [Publication] {
        filteredPublications.filter { selectedPublicationIDs.contains($0.id) }
    }
    
    private var showToolbar: Bool {
        isEditMode && !selectedPublicationIDs.isEmpty
    }

    private var deleteConfirmationTitle: String {
        let itemName = publicationsToDelete.count == 1 ? "publication" : "publications"
        return "Delete \(publicationsToDelete.count) \(itemName)?"
    }
    
    var body: some View {
        publicationListWithAlerts
            .onChange(of: editMode?.wrappedValue) { _, newValue in
                if newValue == EditMode.inactive {
                    selectedPublicationIDs.removeAll()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("accessibility.publications.list"))
    }

    private var publicationList: some View {
        List {
            if filteredPublications.isEmpty {
                emptyStateView
            } else {
                ForEach(filteredPublications) { publication in
                    publicationRow(for: publication)
                }
                .onDelete(perform: handleDelete)
            }
        }
    }

    private var publicationListWithToolbar: some View {
        publicationList
        .navigationTitle(navigationTitle)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: { showingAddSheet = true }) {
                    Label("publications.button.add", systemImage: "plus")
                }
                .accessibilityLabel(Text("accessibility.add.publication"))
                .accessibilityHint(Text("accessibility.add.publication.hint"))
            }
            
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
                    .accessibilityLabel(Text(isEditMode ? "button.done" : "button.edit"))
            }
            
            ToolbarItemGroup(placement: .bottomBar) {
                if showToolbar {
                    Button(role: .destructive) {
                        prepareDelete(selectedPublications)
                    } label: {
                        Label(
                            "Delete \(selectedPublications.count)",
                            systemImage: "trash"
                        )
                    }
                    .disabled(selectedPublications.isEmpty)
                }
            }
        }
    }

    private var publicationListWithSheets: some View {
        publicationListWithToolbar
        .sheet(isPresented: $showingAddSheet) {
            PublicationFormView(
                project: project,
                publication: nil,
                initialType: publicationType
            ) {
                showingAddSheet = false
            }
        }
        .sheet(item: $selectedPublication) { publication in
            PublicationDetailView(publication: publication) {
                selectedPublication = nil
            }
        }
    }

    private var publicationListWithAlerts: some View {
        publicationListWithSheets
        .alert(
            deleteConfirmationTitle,
            isPresented: $showDeleteConfirmation
        ) {
            Button("button.cancel", role: .cancel) {
                publicationsToDelete = []
            }
            Button("publications.button.delete", role: .destructive) {
                confirmDelete()
            }
        } message: {
            Text("publications.delete.confirmation.message")
        }
        .alert(
            NSLocalizedString("publications.delete.failed.title", comment: "Publication deletion failed"),
            isPresented: $showDeleteError
        ) {
            Button("button.ok", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
    }
    
    @ViewBuilder
    private func publicationRow(for publication: Publication) -> some View {
        PublicationRowView(publication: publication)
            .contentShape(Rectangle())
            .onTapGesture {
                if isEditMode {
                    toggleSelection(for: publication)
                } else {
                    selectedPublication = publication
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if !isEditMode {
                    Button(role: .destructive) {
                        prepareDelete([publication])
                    } label: {
                        Label("publications.button.delete", systemImage: "trash")
                    }
                }
            }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            
            Text("publications.empty.title")
                .font(.headline)
            
            Text("publications.empty.message")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
    
    private var navigationTitle: LocalizedStringKey {
        if let type = publicationType {
            switch type {
            case .magazine:
                return "publications.magazines.title"
            case .competition:
                return "publications.competitions.title"
            case .publisher:
                return "publications.publishers.title"
            case .agent:
                return "publications.agents.title"
            case .other:
                return "publications.other.title"
            }
        }
        return "publications.title"
    }
    
    private func toggleSelection(for publication: Publication) {
        if selectedPublicationIDs.contains(publication.id) {
            selectedPublicationIDs.remove(publication.id)
        } else {
            selectedPublicationIDs.insert(publication.id)
        }
    }
    
    private func prepareDelete(_ publications: [Publication]) {
        publicationsToDelete = publications
        showDeleteConfirmation = true
    }
    
    private func confirmDelete() {
        for publication in publicationsToDelete {
            // Fetch all submissions for this publication directly from the context
            // This is more reliable than using the relationship
            let publicationID = publication.id
            let descriptor = FetchDescriptor<Submission>(
                predicate: #Predicate<Submission> { submission in
                    submission.publication?.id == publicationID && submission.isCollection == false
                }
            )
            
            do {
                let submissions = try modelContext.fetch(descriptor)
                
                // Delete all submissions and their submitted files
                for submission in submissions {
                    // Delete all submitted files in this submission
                    if let submittedFiles = submission.submittedFiles {
                        for submittedFile in submittedFiles {
                            modelContext.delete(submittedFile)
                        }
                    }
                    
                    // Delete the submission
                    modelContext.delete(submission)
                }
                
                #if DEBUG
                print("✅ Deleted \(submissions.count) submissions for publication '\(publication.name)'")
                #endif
            } catch {
                #if DEBUG
                print("❌ Error fetching submissions for publication: \(error)")
                #endif
            }
            
            // Delete the publication
            modelContext.delete(publication)
        }
        
        // Save context to persist all deletions
        do {
            try WriteCoalescer.shared.requestSaveAndFlush(reason: "publications-list-delete")
            #if DEBUG
            print("✅ Successfully deleted \(publicationsToDelete.count) publication(s)")
            #endif
        } catch {
            modelContext.rollback()
            deleteErrorMessage = String(
                format: NSLocalizedString(
                    "publications.delete.failed.message",
                    comment: "Publication deletion failed message"
                ),
                error.localizedDescription
            )
            showDeleteError = true
            publicationsToDelete = []
            return
        }
        
        publicationsToDelete = []
        selectedPublicationIDs.removeAll()
        exitEditMode()
    }
    
    private func exitEditMode() {
        withAnimation {
            editMode?.wrappedValue = .inactive
        }
    }
    
    private func handleDelete(at offsets: IndexSet) {
        let publications = offsets.map { filteredPublications[$0] }
        prepareDelete(publications)
    }
}
