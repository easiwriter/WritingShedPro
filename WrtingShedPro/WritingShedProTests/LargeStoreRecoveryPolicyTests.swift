import XCTest
@testable import Writing_Shed_Pro

final class LargeStoreRecoveryPolicyTests: XCTestCase {
    func testIOSDevicesUseControlledSyncWithoutRebasing() {
        XCTAssertTrue(EnsemblesSyncExecutionPolicy.usesControlledSync(isIOSDevice: true))
        XCTAssertTrue(EnsemblesSyncExecutionPolicy.suppressesRebase(isIOSDevice: true))
    }

    func testMacDevicesRetainAutomaticSyncAndRebasing() {
        XCTAssertFalse(EnsemblesSyncExecutionPolicy.usesControlledSync(isIOSDevice: false))
        XCTAssertFalse(EnsemblesSyncExecutionPolicy.suppressesRebase(isIOSDevice: false))
    }

    func testUsesRecoveryAtQuarterOfPhysicalMemory() {
        XCTAssertTrue(
            LargeStoreRecoveryPolicy.shouldUseRecovery(
                storeByteCount: 1_073_741_824,
                physicalMemoryByteCount: 4_294_967_296,
                isIOSDevice: true,
                previousSyncAttemptDidNotComplete: true
            )
        )
    }

    func testDoesNotUseRecoveryBelowQuarterOfPhysicalMemory() {
        XCTAssertFalse(
            LargeStoreRecoveryPolicy.shouldUseRecovery(
                storeByteCount: 1_073_741_823,
                physicalMemoryByteCount: 4_294_967_296,
                isIOSDevice: true,
                previousSyncAttemptDidNotComplete: true
            )
        )
    }

    func testDoesNotUseRecoveryOutsideIOSDevice() {
        XCTAssertFalse(
            LargeStoreRecoveryPolicy.shouldUseRecovery(
                storeByteCount: 2_147_483_648,
                physicalMemoryByteCount: 4_294_967_296,
                isIOSDevice: false,
                previousSyncAttemptDidNotComplete: true
            )
        )
    }

    func testDoesNotUseRecoveryAfterSuccessfulSync() {
        XCTAssertFalse(
            LargeStoreRecoveryPolicy.shouldUseRecovery(
                storeByteCount: 2_147_483_648,
                physicalMemoryByteCount: 4_294_967_296,
                isIOSDevice: true,
                previousSyncAttemptDidNotComplete: false
            )
        )
    }

    func testInterruptedAttemptGetsOneAutomaticRetry() {
        XCTAssertEqual(
            LargeStoreRecoveryPolicy.launchAction(
                previousSyncAttemptDidNotComplete: true,
                automaticRetryUsed: false,
                manualRetryRequested: false
            ),
            .automaticRetry
        )
        XCTAssertEqual(
            LargeStoreRecoveryPolicy.launchAction(
                previousSyncAttemptDidNotComplete: true,
                automaticRetryUsed: true,
                manualRetryRequested: false
            ),
            .recovery
        )
    }

    func testManualRetryAfterInterruptedAutomaticRetry() {
        XCTAssertEqual(
            LargeStoreRecoveryPolicy.launchAction(
                previousSyncAttemptDidNotComplete: true,
                automaticRetryUsed: true,
                manualRetryRequested: true
            ),
            .manualRetry
        )
    }

    func testSuccessfulSyncStartsNormallyEvenWithStaleRetryState() {
        XCTAssertEqual(
            LargeStoreRecoveryPolicy.launchAction(
                previousSyncAttemptDidNotComplete: false,
                automaticRetryUsed: true,
                manualRetryRequested: true
            ),
            .normal
        )
    }

    func testRetryStatePersistsAndSuccessfulSyncResetsTheBudget() throws {
        let suiteName = "LargeStoreRecoveryPolicyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .normal)
        LargeStoreRecoveryPolicy.markSyncAttempt(defaults: defaults)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .automaticRetry)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .recovery)

        LargeStoreRecoveryPolicy.requestManualRetry(defaults: defaults)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .manualRetry)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .recovery)

        LargeStoreRecoveryPolicy.recordSyncSuccess(defaults: defaults)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .normal)
        LargeStoreRecoveryPolicy.markSyncAttempt(defaults: defaults)
        XCTAssertEqual(LargeStoreRecoveryPolicy.prepareForLaunch(defaults: defaults), .automaticRetry)
    }
}
