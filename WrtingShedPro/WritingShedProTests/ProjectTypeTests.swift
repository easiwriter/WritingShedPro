import XCTest
@testable import Writing_Shed_Pro

final class ProjectTypeTests: XCTestCase {
    func testBlankWritingUsesNewRawValue() throws {
        XCTAssertEqual(ProjectType.blank.rawValue, "blankWriting")
        let decoded = try JSONDecoder().decode(
            ProjectType.self,
            from: Data("\"blankWriting\"".utf8)
        )
        XCTAssertEqual(decoded, .blank)
    }

    func testLegacyBlankValuesRemainProse() throws {
        for rawValue in ["blank", "generalPurpose"] {
            let decoded = try JSONDecoder().decode(
                ProjectType.self,
                from: Data("\"\(rawValue)\"".utf8)
            )
            XCTAssertEqual(decoded, .prose)
        }
    }
}
