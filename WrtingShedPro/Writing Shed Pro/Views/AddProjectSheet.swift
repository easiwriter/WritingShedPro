import SwiftUI
import SwiftData

private enum AddWritingKind: Hashable, CaseIterable {
    case blank
    case prose
    case poetry
    case fiction
    case drama
    case journal

    var projectType: ProjectType? {
        switch self {
        case .blank: return .blank
        case .prose: return .prose
        case .poetry: return .poetry
        case .fiction: return .fiction
        case .drama: return .drama
        case .journal: return nil
        }
    }

    var localizedName: String {
        projectType?.localizedName ?? NSLocalizedString("journal.name", comment: "Journal writing type")
    }

    var localizedDescription: String {
        projectType?.localizedDescription
            ?? NSLocalizedString("journal.description", comment: "Journal writing type description")
    }
}

struct AddProjectSheet: View {
    @Binding var isPresented: Bool
    @State var projectName = ""
    @State private var selectedKind: AddWritingKind = .blank
    @State var details = ""
    @State private var showErrorAlert = false
    @State private var errorMessage = ""
    @State private var selectedStyleSheetID: UUID?
    @State private var journalYear = Calendar.current.component(.year, from: Date())
    
    // Fiction-specific state
    @State private var selectedFictionClass: FictionClass = .novel
    @State private var selectedStoryStructure: StoryStructure = .freeform
    
    // Upgrade prompt state
    @State private var upgradePromptReason: UpgradePromptReason?
    
    @Environment(\.modelContext) var modelContext
    @Query private var allProjects: [Project]
    @Query private var allJournals: [Journal]
    @Query(sort: \StyleSheet.name) private var allStyleSheets: [StyleSheet]

    var selectedType: ProjectType {
        selectedKind.projectType ?? .blank
    }

    private var availableStyleSheets: [StyleSheet] {
        StyleSheetService.uniqueStyleSheets(
            from: allStyleSheets,
            preferredSheetID: selectedStyleSheetID
        )
    }
    
    var body: some View {
        NavigationView {
            Form {
                Section(NSLocalizedString("addProject.projectInfo", comment: "Section header for project information")) {
                    TextField(NSLocalizedString("addProject.projectName", comment: "Field label for project name"), text: $projectName)
                        .accessibilityLabel(NSLocalizedString("addProject.projectNameAccessibility", comment: "Accessibility label for project name field"))
                        .onSubmit {
                            if !projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                addProject()
                            }
                        }
                    Picker(NSLocalizedString("addProject.type", comment: "Field label for project type"), selection: $selectedKind) {
                        ForEach(AddWritingKind.allCases, id: \.self) { kind in
                            Text(kind.localizedName).tag(kind)
                        }
                    }
                    .accessibilityLabel(NSLocalizedString("addProject.typeAccessibility", comment: "Accessibility label for project type picker"))

                    Text(selectedKind.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if selectedKind == .journal {
                        TextField(
                            NSLocalizedString("journal.year", comment: "Journal year"),
                            value: $journalYear,
                            format: .number.grouping(.never)
                        )
                        .accessibilityLabel(
                            NSLocalizedString("journal.year", comment: "Journal year")
                        )
                    }
                    
                    // Fiction-specific options
                    if selectedKind == .fiction {
                        Picker(NSLocalizedString("fictionClass.label", comment: "Label for fiction class picker"), selection: $selectedFictionClass) {
                            ForEach(FictionClass.allCases, id: \.self) { fictionClass in
                                Text(fictionClass.localizedName).tag(fictionClass)
                            }
                        }
                        .accessibilityLabel(NSLocalizedString("fictionClass.accessibilityLabel", comment: "Accessibility label for fiction class picker"))
                    }
                    
                    if selectedKind == .fiction || selectedKind == .drama {
                        Picker(NSLocalizedString("addProject.storyStructure", comment: "Story structure picker label"), selection: $selectedStoryStructure) {
                            ForEach(StoryStructure.userFacingCases, id: \.self) { structure in
                                Text(structure.localizedName).tag(structure)
                            }
                        }
                        .accessibilityLabel(NSLocalizedString("addProject.storyStructureAccessibility", comment: "Accessibility label for story structure picker"))
                        
                        if selectedStoryStructure != .freeform {
                            Text(selectedStoryStructure.description)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                Section(NSLocalizedString("addProject.stylesheet", comment: "Section header for stylesheet selection")) {
                    Picker(NSLocalizedString("addProject.stylesheetPicker", comment: "Field label for stylesheet picker"), selection: $selectedStyleSheetID) {
                        ForEach(availableStyleSheets, id: \.id) { sheet in
                            Text(sheet.name).tag(sheet.id as UUID?)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel(NSLocalizedString("addProject.stylesheetAccessibility", comment: "Accessibility label for stylesheet picker"))
                }
                
                Section(NSLocalizedString("addProject.details", comment: "Section header for project details")) {
                    TextEditor(text: $details)
                        .frame(height: 100)
                        .accessibilityLabel(NSLocalizedString("addProject.detailsAccessibility", comment: "Accessibility label for details field"))
                }
            }
            .navigationTitle(NSLocalizedString("addProject.title", comment: "Title for add project sheet"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selectDefaultStyleSheetIfNeeded()
            }
            .onChange(of: allStyleSheets) { _, _ in
                selectDefaultStyleSheetIfNeeded()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("addProject.cancel", comment: "Cancel button")) {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("addProject.add", comment: "Add button")) {
                        addProject()
                    }
                    .disabled(
                        projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || (selectedKind == .journal && !(1...9999).contains(journalYear))
                    )
                    .foregroundColor(.blue)
                }
            }
            .alert(NSLocalizedString("addProject.error", comment: "Error alert title"), isPresented: $showErrorAlert) {
                Button(NSLocalizedString("addProject.ok", comment: "OK button"), role: .cancel) { }
            } message: {
                Text(errorMessage)
            }
            .upgradePrompt(reason: $upgradePromptReason) {
                self.addProject()
            }
        }
        .navigationViewStyle(.stack)
    }
    
    private func addProject() {
        if selectedKind == .journal {
            addJournal()
            return
        }

        guard let selectedType = selectedKind.projectType else { return }
        guard EntitlementManager.shared.canModifyContent(for: selectedType) else {
            upgradePromptReason = .projectLimit(projectType: selectedType)
            return
        }

        do {
            _ = try ProjectCreationService.createProject(
                name: projectName,
                type: selectedType,
                fictionClass: selectedType == .fiction ? selectedFictionClass : nil,
                storyStructure: selectedStoryStructure,
                details: details,
                styleSheet: availableStyleSheets.first(where: { $0.id == selectedStyleSheetID }),
                allProjects: allProjects,
                modelContext: modelContext
            )
            isPresented = false
        } catch OnboardingCreationError.projectLimit(let projectType) {
            upgradePromptReason = .projectLimit(projectType: projectType)
        } catch {
            errorMessage = error.localizedDescription
            showErrorAlert = true
        }
    }

    private func addJournal() {
        do {
            _ = try JournalService.createJournal(
                name: projectName,
                year: journalYear,
                styleSheet: availableStyleSheets.first(where: { $0.id == selectedStyleSheetID }),
                allJournals: allJournals,
                modelContext: modelContext
            )
            isPresented = false
        } catch JournalServiceError.journalLimit {
            upgradePromptReason = .journalLimit
        } catch {
            errorMessage = error.localizedDescription
            showErrorAlert = true
        }
    }

    private func selectDefaultStyleSheetIfNeeded() {
        guard selectedStyleSheetID == nil else { return }
        selectedStyleSheetID = availableStyleSheets.first(where: \.isSystemStyleSheet)?.id
            ?? availableStyleSheets.first?.id
    }
}
