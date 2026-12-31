//
//  UpgradePromptReasonTests.swift
//  WritingShedProTests
//
//  Created by Keith Lander on 01/02/2026.
//

import XCTest
@testable import Writing_Shed_Pro

final class UpgradePromptReasonTests: XCTestCase {
    func testExpiredTrialFeedbackPromptCanOnlyBeClaimedOnce() {
        let suiteName = "TrialFeedbackPromptTrackerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let trialStartDate = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertTrue(TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: .trialAndFullAccess,
            coreAccessState: .trialExpired,
            trialStartDate: trialStartDate,
            defaults: defaults
        ))
        XCTAssertFalse(TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: .trialAndFullAccess,
            coreAccessState: .trialExpired,
            trialStartDate: trialStartDate,
            defaults: defaults
        ))

        TrialFeedbackPromptTracker.reset(for: trialStartDate, defaults: defaults)

        XCTAssertTrue(TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: .trialAndFullAccess,
            coreAccessState: .trialExpired,
            trialStartDate: trialStartDate,
            defaults: defaults
        ))
    }

    func testTrialFeedbackPromptDoesNotClaimBeforeTrialExpires() {
        let suiteName = "TrialFeedbackPromptTrackerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let trialStartDate = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertFalse(TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: .trialAndFullAccess,
            coreAccessState: .trialActive(expiresAt: Date()),
            trialStartDate: trialStartDate,
            defaults: defaults
        ))
        XCTAssertTrue(TrialFeedbackPromptTracker.claimIfEligible(
            purchaseModel: .trialAndFullAccess,
            coreAccessState: .trialExpired,
            trialStartDate: trialStartDate,
            defaults: defaults
        ))
    }

    
    // MARK: - Project Type Tests
    
    func testProjectTypeForProjectLimit() {
        let reason = UpgradePromptReason.projectLimit(projectType: .poetry)
        XCTAssertEqual(reason.projectType, .poetry)
    }
    
    func testProjectTypeForFileLimit() {
        let reason = UpgradePromptReason.fileLimit(projectType: .fiction)
        XCTAssertEqual(reason.projectType, .fiction)
    }
    
    func testProjectTypeForExportBlocked() {
        let reason = UpgradePromptReason.exportBlocked(projectType: .drama)
        XCTAssertEqual(reason.projectType, .drama)
    }
    
    func testProjectTypeForPrintBlocked() {
        let reason = UpgradePromptReason.printBlocked(projectType: .prose)
        XCTAssertEqual(reason.projectType, .prose)
    }

    func testProjectTypeForConversionBlocked() {
        let reason = UpgradePromptReason.conversionBlocked(projectType: .fiction)
        XCTAssertEqual(reason.projectType, .fiction)
        XCTAssertEqual(reason.requiredProduct, .fictionWriter)
        XCTAssertFalse(reason.title.isEmpty)
        XCTAssertTrue(reason.message.contains("Fiction"))
    }
    
    // MARK: - Required Product Tests
    
    func testBlockedActionsRequireMatchingStudio() {
        for type in ProjectType.allCases {
            let reasons: [UpgradePromptReason] = [
                .projectLimit(projectType: type), .fileLimit(projectType: type),
                .exportBlocked(projectType: type), .printBlocked(projectType: type),
                .conversionBlocked(projectType: type)
            ]
            for reason in reasons {
                XCTAssertEqual(reason.requiredProduct, WSPProduct.product(for: type))
            }

            func testJournalPromptRequiresJournalStudio() {
                XCTAssertEqual(UpgradePromptReason.journalLimit.requiredProduct, .journalStudio)
            }
        }
    }
    
    // MARK: - Title Tests
    
    func testTitlesAreNotEmpty() {
        let reasons: [UpgradePromptReason] = [
            .projectLimit(projectType: .prose),
            .fileLimit(projectType: .poetry),
            .exportBlocked(projectType: .fiction),
            .printBlocked(projectType: .drama)
        ]
        
        for reason in reasons {
            XCTAssertFalse(reason.title.isEmpty, "Title should not be empty for \(reason)")
        }
    }
    
    func testTitlesAreDistinct() {
        XCTAssertEqual(UpgradePromptReason.projectLimit(projectType: .prose).title, "Project Limit Reached")
        XCTAssertEqual(UpgradePromptReason.fileLimit(projectType: .prose).title, "File Limit Reached")
        XCTAssertEqual(UpgradePromptReason.exportBlocked(projectType: .prose).title, "Export Unavailable")
        XCTAssertEqual(UpgradePromptReason.printBlocked(projectType: .prose).title, "Print Unavailable")
    }
    
    // MARK: - Message Tests
    
    func testMessagesAreNotEmpty() {
        let reasons: [UpgradePromptReason] = [
            .projectLimit(projectType: .prose),
            .fileLimit(projectType: .poetry),
            .exportBlocked(projectType: .fiction),
            .printBlocked(projectType: .drama)
        ]
        
        for reason in reasons {
            XCTAssertFalse(reason.message.isEmpty, "Message should not be empty for \(reason)")
        }
    }
    
    func testMessagesContainStudioName() {
        let reason = UpgradePromptReason.projectLimit(projectType: .poetry)
        XCTAssertTrue(reason.message.contains(WSPProduct.poetryWriter.displayName))
    }
    
    func testMessagesContainProjectType() {
        let reason = UpgradePromptReason.projectLimit(projectType: .fiction)
        XCTAssertTrue(reason.message.contains("fiction"))
    }
}
