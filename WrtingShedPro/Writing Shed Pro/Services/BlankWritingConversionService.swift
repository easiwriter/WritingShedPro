import Foundation
import SwiftData

struct BlankWritingConversionOptions {
    let targetType: ProjectType
    let fictionClass: FictionClass
    let storyStructure: StoryStructure
    let dramaScriptType: DramaScriptType
}

@MainActor
struct BlankWritingConversionDependencies {
    let canConvert: (ProjectType) -> Bool
    let save: (_ reason: String) throws -> Void

    static let live = BlankWritingConversionDependencies(
        canConvert: { EntitlementManager.shared.canConvertBlankWriting(to: $0) },
        save: { reason in
            try WriteCoalescer.shared.requestSaveAndFlush(reason: reason)
        }
    )
}

enum BlankWritingConversionError: LocalizedError {
    case sourceIsNotBlank
    case invalidTarget
    case filesFolderUnavailable
    case accessRequired
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .sourceIsNotBlank:
            return NSLocalizedString(
                "blankConversion.error.notBlank",
                comment: "Conversion attempted on non-Blank writing"
            )
        case .invalidTarget:
            return NSLocalizedString(
                "blankConversion.error.invalidTarget",
                comment: "Blank selected as conversion target"
            )
        case .filesFolderUnavailable:
            return NSLocalizedString(
                "blankConversion.error.filesUnavailable",
                comment: "Blank Files folder unavailable"
            )
        case .accessRequired:
            return NSLocalizedString(
                "blankConversion.error.accessRequired",
                comment: "Conversion requires active trial or Full Access"
            )
        case .saveFailed(let error):
            return String(
                format: NSLocalizedString(
                    "blankConversion.error.saveFailed",
                    comment: "Blank conversion save failure"
                ),
                error.localizedDescription
            )
        }
    }
}

@MainActor
struct BlankWritingConversionService {
    static func convert(
        project: Project,
        options: BlankWritingConversionOptions,
        modelContext: ModelContext,
        dependencies: BlankWritingConversionDependencies = .live
    ) throws {
        guard project.type == .blank else {
            throw BlankWritingConversionError.sourceIsNotBlank
        }
        guard options.targetType != .blank else {
            throw BlankWritingConversionError.invalidTarget
        }
        guard dependencies.canConvert(options.targetType) else {
            throw BlankWritingConversionError.accessRequired
        }

        let rootFolders = (project.folders ?? []).filter { $0.parentFolder == nil }
        let filesName = NSLocalizedString("folder.files", comment: "Blank writing files folder")
        guard let filesFolder = rootFolders.first(where: { $0.name == filesName })
                ?? (rootFolders.count == 1 ? rootFolders.first : nil) else {
            throw BlankWritingConversionError.filesFolderUnavailable
        }

        let destinationName = destinationFolderName(for: options)
        let originalTypeRaw = project.typeRaw
        let originalFictionClassRaw = project.fictionClassRaw
        let originalStoryStructureRaw = project.storyStructureRaw
        let originalDramaScriptTypeRaw = project.dramaScriptTypeRaw
        let originalModifiedDate = project.modifiedDate
        let originalFolderName = filesFolder.name
        let originalFolderOrder = filesFolder.userOrder
        let files = (filesFolder.textFiles ?? []).sorted {
            ($0.userOrder ?? 0, $0.createdDate) < ($1.userOrder ?? 0, $1.createdDate)
        }
        let originalWorkflowStatuses = Dictionary(
            uniqueKeysWithValues: files.map { ($0.id, $0.workflowStatusRaw) }
        )

        project.type = options.targetType
        project.fictionClassRaw = options.targetType == .fiction
            ? options.fictionClass.rawValue
            : nil
        project.storyStructureRaw = options.targetType == .fiction || options.targetType == .drama
            ? options.storyStructure.rawValue
            : nil
        project.dramaScriptTypeRaw = options.targetType == .drama
            ? options.dramaScriptType.rawValue
            : nil
        project.modifiedDate = Date()
        filesFolder.name = destinationName
        filesFolder.userOrder = destinationFolderOrder(for: options)

        let createdFolders = ProjectTemplateService.createDefaultFolders(
            for: project,
            in: modelContext,
            requestSave: false,
            excludingRootFolderNames: [destinationName]
        )

        var createdScenes: [StoryScene] = []
        for (index, file) in files.enumerated() {
            file.workflowStatusRaw = WorkflowStatus.draft.rawValue
            guard options.targetType == .fiction || options.targetType == .drama else {
                continue
            }

            let scene = StoryScene(
                name: file.name,
                userOrder: file.userOrder ?? index
            )
            scene.createdDate = file.createdDate
            scene.modifiedDate = file.modifiedDate
            scene.project = project
            scene.textFile = file
            modelContext.insert(scene)
            createdScenes.append(scene)
        }

        do {
            try dependencies.save("blank-writing-conversion")
            DeduplicationService.clearTombstone(
                name: project.name ?? "",
                typeRaw: options.targetType.rawValue
            )
            ReviewManager.shared.recordSignificantEvent()
        } catch {
            project.typeRaw = originalTypeRaw
            project.fictionClassRaw = originalFictionClassRaw
            project.storyStructureRaw = originalStoryStructureRaw
            project.dramaScriptTypeRaw = originalDramaScriptTypeRaw
            project.modifiedDate = originalModifiedDate
            filesFolder.name = originalFolderName
            filesFolder.userOrder = originalFolderOrder
            for file in files {
                file.workflowStatusRaw = originalWorkflowStatuses[file.id] ?? nil
            }
            for scene in createdScenes {
                scene.textFile = nil
                scene.project = nil
                modelContext.delete(scene)
            }
            createdFolders.forEach(modelContext.delete)
            throw BlankWritingConversionError.saveFailed(error)
        }
    }

    static func destinationFolderName(
        for options: BlankWritingConversionOptions
    ) -> String {
        let key: String
        switch options.targetType {
        case .blank:
            key = "folder.files"
        case .prose:
            key = "folder.prose"
        case .poetry:
            key = "folder.poems"
        case .fiction:
            key = options.fictionClass == .verseNovel ? "folder.episodes" : "folder.scenes"
        case .drama:
            key = "folder.scenes"
        }
        return NSLocalizedString(key, comment: "Converted writing content folder")
    }

    private static func destinationFolderOrder(
        for options: BlankWritingConversionOptions
    ) -> Int {
        switch options.targetType {
        case .blank:
            return 0
        case .poetry:
            return 1
        case .prose, .fiction, .drama:
            return 2
        }
    }
}
