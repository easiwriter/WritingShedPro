import XCTest
@testable import Writing_Shed_Pro

final class SalesReporterTests: XCTestCase {
    func testOnlyProductionTransactionsAreReportedAsSales() {
        XCTAssertTrue(SalesReporter.shouldReport(environment: .production))
        XCTAssertFalse(SalesReporter.shouldReport(environment: .sandbox))
        XCTAssertFalse(SalesReporter.shouldReport(environment: .xcode))
    }

    func testLegacyPayloadDoesNotIncludeTrialLink() throws {
        let payload = SalesReportPayload(
            transactionID: "legacy-transaction",
            productID: WSPProduct.proseWriter.rawValue,
            purchaseDate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any]
        )

        XCTAssertEqual(json["transactionID"] as? String, "legacy-transaction")
        XCTAssertEqual(json["productID"] as? String, WSPProduct.proseWriter.rawValue)
        XCTAssertEqual(json["purchaseDate"] as? Int, 1_700_000_000_000)
        XCTAssertNil(json["trialTransactionID"])
        XCTAssertNil(json["trialPurchaseDate"])
    }

    func testFullAccessPayloadIncludesTrialCohortLink() throws {
        let payload = SalesReportPayload(
            transactionID: "full-access-transaction",
            productID: WSPProduct.fullAccess.rawValue,
            purchaseDate: Date(timeIntervalSince1970: 1_710_000_000),
            trialTransactionID: "trial-transaction",
            trialPurchaseDate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any]
        )

        XCTAssertEqual(json["transactionID"] as? String, "full-access-transaction")
        XCTAssertEqual(json["productID"] as? String, WSPProduct.fullAccess.rawValue)
        XCTAssertEqual(json["purchaseDate"] as? Int, 1_710_000_000_000)
        XCTAssertEqual(json["trialTransactionID"] as? String, "trial-transaction")
        XCTAssertEqual(json["trialPurchaseDate"] as? Int, 1_700_000_000_000)
    }

    func testTrialFunnelPayloadContainsOnlyAnonymousActivationData() throws {
        let payload = SalesReporter.TrialFunnelPayload(
            trialID: "123e4567-e89b-42d3-a456-426614174000",
            event: TrialFunnelEvent.onboardingCompleted.rawValue,
            occurredAt: 1_700_000_000_000,
            appVersion: "21.0",
            platform: "iPadOS"
        )

        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any]
        )

        XCTAssertEqual(
            Set(json.keys),
            Set(["trialID", "event", "occurredAt", "appVersion", "platform"])
        )
        XCTAssertEqual(json["event"] as? String, "onboardingCompleted")
        XCTAssertNil(json["filename"])
        XCTAssertNil(json["content"])
    }

    func testSuccessfulVerificationPersistsAcrossReporterInstances() async {
        let suiteName = "SalesReporterTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = SalesReportState(defaults: defaults)
        let firstAttempt = await state.begin(transactionID: 12345)
        XCTAssertTrue(firstAttempt)
        await state.succeed(transactionID: 12345)
        let repeatedAttempt = await state.begin(transactionID: 12345)
        XCTAssertFalse(repeatedAttempt)

        let restoredState = SalesReportState(defaults: defaults)
        let restoredAttempt = await restoredState.begin(transactionID: 12345)
        XCTAssertFalse(restoredAttempt)
    }

    func testFailedVerificationCanRetry() async {
        let suiteName = "SalesReporterTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = SalesReportState(defaults: defaults)
        let firstAttempt = await state.begin(transactionID: 67890)
        XCTAssertTrue(firstAttempt)
        await state.fail(transactionID: 67890)
        let retryAttempt = await state.begin(transactionID: 67890)
        XCTAssertTrue(retryAttempt)
    }
}
