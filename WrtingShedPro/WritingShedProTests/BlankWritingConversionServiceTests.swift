import XCTest
import SwiftData
@testable import Writing_Shed_Pro

@MainActor
final class BlankWritingConversionServiceTests: XCTestCase {
    private var modelContainer: ModelContainer!
    private var modelContext: ModelContext!

    override func setUp() {
        super.setUp()
        let schema = Schema([
            Project.self, Folder.self, TextFile.self, Version.self,
            TrashItem.self, StyleSheet.self, TextStyleModel.self,
            PageSetup.self, PrinterPaper.self,
            Publication.self, Submission.self, SubmittedFile.self,
            CommentModel.self, FootnoteModel.self, PoetryFormModel.self,
            StoryScene.self, Chapter.self, Character.self, Location.self,
            CustomAttribute.self, PlotElement.self,
            Act.self, ProseSection.self,
            PoetryCollection.self, Book.self,
            TextFileSectionLink.self, TextFileCollectionLink.self,
            SceneChapterLink.self, SceneActLink.self, SceneBookLink.self,
            ScenePlotElementLink.self, SceneCharacterLink.self,
            CharacterPlotElementLink.self, LocationPlotElementLink.self
        ])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        modelContainer = try! ModelContainer(for: schema, configurations: configuration)
        modelContext = ModelContext(modelContainer)
    }

    override func tearDown() {
        modelContext = nil
        modelContainer = nil
        super.tearDown()
    }

    func testConvertingToProsePreservesFileAndFolderIdentity() throws {
        let project = try makeBlankWriting()
        let filesFolder = try XCTUnwrap(project.folders?.first)
        let file = TextFile(
            name: "Opening",
            initialContent: "Original content",
            parentFolder: filesFolder
        )
        let originalModifiedDate = file.modifiedDate
        modelContext.insert(file)
        try modelContext.save()

        let originalFolderID = filesFolder.id
        let originalFileID = file.id
        let originalVersionID = try XCTUnwrap(file.currentVersion?.id)

        try BlankWritingConversionService.convert(
            project: project,
            options: options(targetType: .prose),
            modelContext: modelContext,
            dependencies: testDependencies()
        )

        XCTAssertEqual(project.type, .prose)
        XCTAssertEqual(filesFolder.id, originalFolderID)
        XCTAssertEqual(filesFolder.name, "Prose")
        XCTAssertEqual(filesFolder.userOrder, 2)
        XCTAssertEqual(file.id, originalFileID)
        XCTAssertEqual(file.parentFolder?.id, originalFolderID)
        XCTAssertEqual(file.currentVersion?.id, originalVersionID)
        XCTAssertEqual(file.currentVersion?.content, "Original content")
        XCTAssertEqual(file.modifiedDate, originalModifiedDate)
        XCTAssertEqual(file.workflowStatus, .draft)
        XCTAssertNil((project.folders ?? []).first(where: { $0.name == "Files" }))
        XCTAssertNotNil((project.folders ?? []).first(where: { $0.name == "Manuscript" }))
    }

    func testConvertingToFictionCreatesScenesForExistingFiles() throws {
        let project = try makeBlankWriting()
        let filesFolder = try XCTUnwrap(project.folders?.first)
        let first = TextFile(name: "One", initialContent: "First", parentFolder: filesFolder)
        let second = TextFile(name: "Two", initialContent: "Second", parentFolder: filesFolder)
        first.userOrder = 2
        second.userOrder = 4
        modelContext.insert(first)
        modelContext.insert(second)
        try modelContext.save()

        try BlankWritingConversionService.convert(
            project: project,
            options: options(targetType: .fiction, fictionClass: .novel),
            modelContext: modelContext,
            dependencies: testDependencies()
        )

        XCTAssertEqual(project.type, .fiction)
        XCTAssertEqual(project.fictionClass, .novel)
        XCTAssertEqual(filesFolder.name, "Scenes")
        XCTAssertNotNil((project.folders ?? []).first(where: { $0.name == "Chapters" }))
        XCTAssertEqual(project.scenes?.count, 2)
        XCTAssertEqual(first.scene?.name, "One")
        XCTAssertEqual(first.scene?.userOrder, 2)
        XCTAssertEqual(second.scene?.name, "Two")
        XCTAssertEqual(second.scene?.userOrder, 4)
    }

    func testConversionRequiresUnlockedCoreMutations() throws {
        let project = try makeBlankWriting()

        XCTAssertThrowsError(
            try BlankWritingConversionService.convert(
                project: project,
                options: options(targetType: .poetry),
                modelContext: modelContext,
                dependencies: BlankWritingConversionDependencies(
                    canConvert: { _ in false },
                    save: { _ in XCTFail("Conversion should not save") }
                )
            )
        ) { error in
            guard case BlankWritingConversionError.accessRequired = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        XCTAssertEqual(project.type, .blank)
        XCTAssertEqual(project.folders?.map(\.name), ["Files"])
    }

    func testSpecializedWritingCannotBeConvertedAgain() throws {
        let project = Project(name: "Prose", type: .prose)
        modelContext.insert(project)

        XCTAssertThrowsError(
            try BlankWritingConversionService.convert(
                project: project,
                options: options(targetType: .poetry),
                modelContext: modelContext,
                dependencies: testDependencies()
            )
        ) { error in
            guard case BlankWritingConversionError.sourceIsNotBlank = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        func testFailedSaveRestoresBlankWritingState() throws {
            let project = try makeBlankWriting()
            let filesFolder = try XCTUnwrap(project.folders?.first)
            let file = TextFile(name: "Draft", initialContent: "Text", parentFolder: filesFolder)
            modelContext.insert(file)
            try modelContext.save()

            XCTAssertThrowsError(
                try BlankWritingConversionService.convert(
                    project: project,
                    options: options(targetType: .drama),
                    modelContext: modelContext,
                    dependencies: BlankWritingConversionDependencies(
                        canConvert: { _ in true },
                        save: { _ in throw ConversionTestError.saveFailed }
                    )
                )
            ) { error in
                guard case BlankWritingConversionError.saveFailed = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }

            XCTAssertEqual(project.type, .blank)
            XCTAssertNil(project.dramaScriptTypeRaw)
            XCTAssertEqual(filesFolder.name, "Files")
            XCTAssertEqual(filesFolder.userOrder, 0)
            XCTAssertNil(file.workflowStatus)
            XCTAssertNil(file.scene)
        }
    }

    private func makeBlankWriting() throws -> Project {
        let project = Project(name: "Blank", type: .blank)
        modelContext.insert(project)
        ProjectTemplateService.createDefaultFolders(
            for: project,
            in: modelContext,
            requestSave: false
        )
        try modelContext.save()
        return project
    }

    private func options(
        targetType: ProjectType,
        fictionClass: FictionClass = .novel
    ) -> BlankWritingConversionOptions {
        BlankWritingConversionOptions(
            targetType: targetType,
            fictionClass: fictionClass,
            storyStructure: .freeform,
            dramaScriptType: .film
        )
    }

    private func testDependencies() -> BlankWritingConversionDependencies {
        BlankWritingConversionDependencies(
            canConvert: { _ in true },
            save: { [unowned self] _ in
                try modelContext.save()
            }
        )
    }
}

private enum ConversionTestError: Error {
    case saveFailed
}
