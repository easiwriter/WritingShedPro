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
}
