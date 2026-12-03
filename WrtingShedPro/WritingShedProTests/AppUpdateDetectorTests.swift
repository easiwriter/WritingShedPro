import XCTest
@testable import Writing_Shed_Pro

final class AppUpdateDetectorTests: XCTestCase {
    func testNewInstallDoesNotBecomeEligibleLaterInSameLaunch() {
        let suiteName = "AppUpdateDetectorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(
            AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: false,
                defaults: defaults
            )
        )

        AppUpdateDetector.markPresented(version: "21.2", defaults: defaults)

        XCTAssertFalse(
            AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: false,
                defaults: defaults
            )
        )
    }

    func testPreviousInstallSeesTerminologyNoticeOnce() {
        let suiteName = "AppUpdateDetectorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        AppUpdateDetector.markPresented(version: "21.1", defaults: defaults)

        XCTAssertTrue(
            AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: false,
                defaults: defaults
            )
        )

        AppUpdateDetector.markWritingTerminologyNoticePresented(defaults: defaults)

        XCTAssertFalse(
            AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: false,
                defaults: defaults
            )
        )
    }

    func testExistingWritingMakesInstallEligibleWithoutVersionHistory() {
        let suiteName = "AppUpdateDetectorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(
            AppUpdateDetector.shouldPresentWritingTerminologyNotice(
                hasExistingWriting: true,
                defaults: defaults
            )
        )
    }
}
