import SwiftData
import XCTest
@testable import Writing_Shed_Pro

@MainActor
final class WritingListSectionTests: XCTestCase {
    func testDisclosureStatePersistsCollapsedSections() {
        let suiteName = "WritingListSectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let collapsedSectionIDs = Set([UUID(), UUID()])

        WritingSectionDisclosureState.save(collapsedSectionIDs, defaults: defaults)

        XCTAssertEqual(
            WritingSectionDisclosureState.restore(defaults: defaults),
            collapsedSectionIDs
        )
    }

    func testDisclosureStatePersistsAllSectionsOpen() {
        let suiteName = "WritingListSectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        WritingSectionDisclosureState.save([UUID()], defaults: defaults)

        WritingSectionDisclosureState.save([], defaults: defaults)

        XCTAssertTrue(WritingSectionDisclosureState.restore(defaults: defaults).isEmpty)
    }

    func testDisclosureStateIgnoresInvalidStoredIdentifiers() {
        let suiteName = "WritingListSectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let validSectionID = UUID()
        defaults.set([validSectionID.uuidString, "not-a-uuid"], forKey: "writingSectionCollapsedIDs")

        XCTAssertEqual(
            WritingSectionDisclosureState.restore(defaults: defaults),
            [validSectionID]
        )
    }

    func testSectionCanContainProjectsAndJournals() throws {
        let container = try TestModelContainerFactory.make()
        let context = container.mainContext
        let section = WritingListSection(name: "Current Work", userOrder: 0)
        let project = Project(name: "Novel", type: .fiction)
        let journal = Journal(name: "Journal 2026", year: 2026)

        context.insert(section)
        context.insert(project)
        context.insert(journal)
        project.writingListSection = section
        journal.writingListSection = section
        try context.save()

        XCTAssertEqual(project.writingListSection?.id, section.id)
        XCTAssertEqual(journal.writingListSection?.id, section.id)
    }

    func testDeletingSectionUnassignsContentsWithoutDeletingThem() throws {
        let container = try TestModelContainerFactory.make()
        let context = container.mainContext
        let section = WritingListSection(name: "Archive", userOrder: 0)
        let project = Project(name: "Memoir", type: .prose)
        let journal = Journal(name: "Journal 2025", year: 2025)

        context.insert(section)
        context.insert(project)
        context.insert(journal)
        project.writingListSection = section
        journal.writingListSection = section
        try context.save()

        context.delete(section)
        try context.save()

        XCTAssertNil(project.writingListSection)
        XCTAssertNil(journal.writingListSection)
        XCTAssertFalse(project.isTrashed)
        XCTAssertFalse(journal.isTrashed)
    }
}
