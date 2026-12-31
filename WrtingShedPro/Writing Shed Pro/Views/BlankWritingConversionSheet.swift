import SwiftUI
import SwiftData

struct BlankWritingConversionSheet: View {
    let project: Project

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var targetType: ProjectType = .prose
    @State private var fictionClass: FictionClass = .novel
    @State private var storyStructure: StoryStructure = .freeform
    @State private var dramaScriptType: DramaScriptType = .film
    @State private var upgradePromptReason: UpgradePromptReason?
    @State private var errorMessage = ""
    @State private var showError = false
    @State private var isConverting = false

    private let targetTypes = ProjectType.allCases.filter { $0 != .blank }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        NSLocalizedString(
                            "blankConversion.explanation",
                            comment: "Blank conversion explanation"
                        )
                    )
                }

                Section(NSLocalizedString("blankConversion.targetType", comment: "Conversion target type")) {
                    Picker(
                        NSLocalizedString("blankConversion.targetType", comment: "Conversion target type"),
                        selection: $targetType
                    ) {
                        ForEach(targetTypes, id: \.self) { type in
                            Text(type.localizedName).tag(type)
                        }
                    }

                    Text(targetType.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if targetType == .fiction {
                    Section(NSLocalizedString("fictionClass.label", comment: "Fiction class")) {
                        Picker(
                            NSLocalizedString("fictionClass.label", comment: "Fiction class"),
                            selection: $fictionClass
                        ) {
                            ForEach(FictionClass.allCases, id: \.self) { value in
                                Text(value.localizedName).tag(value)
                            }
                        }
                    }
                }

                if targetType == .fiction || targetType == .drama {
                    Section(NSLocalizedString("storyStructure.label", comment: "Story structure")) {
                        Picker(
                            NSLocalizedString("storyStructure.label", comment: "Story structure"),
                            selection: $storyStructure
                        ) {
                            ForEach(StoryStructure.allCases, id: \.self) { value in
                                Text(value.localizedName).tag(value)
                            }
                        }
                    }
                }

                if targetType == .drama {
                    Section(NSLocalizedString("drama.scriptType", comment: "Drama script type")) {
                        Picker(
                            NSLocalizedString("drama.scriptType", comment: "Drama script type"),
                            selection: $dramaScriptType
                        ) {
                            ForEach(DramaScriptType.allCases, id: \.self) { value in
                                Text(value.localizedName).tag(value)
                            }
                        }
                    }
                }

                Section {
                    Text(
                        NSLocalizedString(
                            "blankConversion.oneWayWarning",
                            comment: "One-way conversion warning"
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(
                NSLocalizedString("blankConversion.title", comment: "Blank conversion title")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("button.cancel", comment: "Cancel")) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("blankConversion.convert", comment: "Convert writing")) {
                        convert()
                    }
                    .disabled(isConverting)
                }
            }
        }
        .upgradePrompt(reason: $upgradePromptReason) {
            convert()
        }
        .alert(
            NSLocalizedString("blankConversion.error.title", comment: "Conversion error title"),
            isPresented: $showError
        ) {
            Button(NSLocalizedString("button.ok", comment: "OK"), role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private func convert() {
        guard EntitlementManager.shared.canConvertBlankWriting(to: targetType) else {
            upgradePromptReason = .conversionBlocked(projectType: targetType)
            return
        }

        isConverting = true
        defer { isConverting = false }

        let options = BlankWritingConversionOptions(
            targetType: targetType,
            fictionClass: fictionClass,
            storyStructure: storyStructure,
            dramaScriptType: dramaScriptType
        )

        do {
            try BlankWritingConversionService.convert(
                project: project,
                options: options,
                modelContext: modelContext
            )
            dismiss()
        } catch BlankWritingConversionError.accessRequired {
            upgradePromptReason = .conversionBlocked(projectType: targetType)
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
