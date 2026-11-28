import Foundation

enum OperatorSalesRange: String, CaseIterable, Hashable, Identifiable {
    case oneDay = "1d"
    case sevenDays = "7d"
    case twoWeeks = "2w"
    case fiveWeeks = "5w"
    case thirteenWeeks = "13w"
    case twentySixWeeks = "26w"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .oneDay: return "1 Day"
        case .sevenDays: return "7 Days"
        case .twoWeeks: return "2 Weeks"
        case .fiveWeeks: return "5 Weeks"
        case .thirteenWeeks: return "13 Weeks"
        case .twentySixWeeks: return "26 Weeks"
        }
    }
}

struct OperatorSalesRecord: Identifiable, Codable, Equatable {
    let month: String
    let projectType: String
    let count: Int
    let updatedAt: TimeInterval

    var id: String { "\(month)-\(projectType)" }

    var displayName: String {
        switch projectType {
        case "prose": return "Prose"
        case "poetry": return "Poetry"
        case "fiction": return "Fiction"
        case "drama": return "Drama"
        case "bundle": return "All-in Bundle"
        case "trial": return "Unconverted Trials"
        case "convertedTrial": return "Converted Trials"
        case "fullAccess": return "Direct Full Access"
        case "manuscriptAnalyst": return "Manuscript Analyst"
        default: return projectType
        }
    }

    var sortOrder: Int {
        switch projectType {
        case "prose": return 0
        case "poetry": return 1
        case "fiction": return 2
        case "drama": return 3
        case "bundle": return 4
        case "trial": return 5
        case "convertedTrial": return 6
        case "fullAccess": return 7
        case "manuscriptAnalyst": return 8
        default: return 99
        }
    }
}

struct OperatorSalesResponse: Codable {
    let selectedRange: String
    let sales: [OperatorSalesRecord]
    let appleSales: [OperatorAppleSalesRecord]?
    let appDownloads: [OperatorAppDownloadRecord]?
    let appleSalesStatus: OperatorAppleSalesStatus?
    let trialMetrics: OperatorTrialMetrics?
    let trialFunnel: [OperatorTrialFunnelMetric]?
    let deviceReportedSales: [OperatorSalesRecord]?
    let verificationFailures: [OperatorVerificationFailure]?
}

struct OperatorTrialFunnelMetric: Identifiable, Codable, Equatable {
    let event: String
    let participants: Int

    var id: String { event }

    var displayName: String {
        switch event {
        case "onboardingViewed": return "Onboarding Viewed"
        case "onboardingGuideOpened": return "Quick Start Opened"
        case "onboardingCompleted": return "Onboarding Completed"
        case "onboardingSkipped": return "Onboarding Skipped"
        case "starterProjectCreated": return "Starter Project Created"
        case "returnedDay2": return "Returned on/after Day 2"
        case "returnedDay7": return "Returned on/after Day 7"
        case "paywallViewed": return "Full Access Viewed"
        case "purchaseStarted": return "Purchase Started"
        case "purchaseCancelled": return "Purchase Cancelled"
        case "purchasePending": return "Purchase Pending"
        case "purchaseFailed": return "Purchase Failed"
        case "fullAccessPurchased": return "Full Access Purchased"
        default: return event
        }
    }
}

struct OperatorAppDownloadRecord: Identifiable, Codable, Equatable {
    let platform: String
    let downloads: Int
    let updatedAt: TimeInterval

    var id: String { platform }

    var displayName: String {
        switch platform {
        case "iOS": return "iOS"
        case "macOS": return "macOS"
        default: return platform
        }
    }
}

struct OperatorAppleSalesRecord: Identifiable, Codable, Equatable {
    let productID: String
    let purchases: Int
    let refunds: Int
    let updatedAt: TimeInterval

    var id: String { productID }

    var displayName: String {
        switch productID {
        case "com.writingshedpro.prosewriter": return "Prose Writer"
        case "com.writingshedpro.poetrywriter": return "Poetry Writer"
        case "com.writingshedpro.fictionwriter": return "Fiction Writer"
        case "com.writingshedpro.dramawriter": return "Drama Writer"
        case "com.writingshedpro.allinbundle": return "All-in Bundle"
        case "com.writingshedpro.fullaccess": return "Full Access"
        case "com.writingshedpro.manuscriptanalyst": return "Manuscript Analyst"
        default: return productID
        }
    }

    var netPurchases: Int {
        purchases - refunds
    }
}

struct OperatorAppleSalesStatus: Codable, Equatable {
    let isConfigured: Bool
    let importedDays: Int
    let lastImportedAt: TimeInterval?
}

struct OperatorAppleSalesSyncResponse: Codable {
    let ok: Bool
    let nextCursor: String?
}

struct OperatorTrialMetrics: Codable, Equatable {
    let month: String
    let starts: Int
    let scheduledEnds: Int
    let observedExpiries: Int
    let conversions: Int
    let activeAtMonthEnd: Int
    let trackingStartedAt: TimeInterval?
    let isAvailable: Bool?
    let isPartial: Bool?
}

struct OperatorClearVerificationFailuresResponse: Codable {
    let ok: Bool
    let deletedCount: Int
}

struct OperatorVerificationFailure: Identifiable, Codable, Equatable {
    let transactionID: String
    let productID: String
    let category: String
    let statusCode: Int
    let reason: String
    let firstSeenAt: TimeInterval
    let lastSeenAt: TimeInterval
    let attemptCount: Int
    let isResolved: Bool
    let resolvedAt: TimeInterval?

    var id: String { "\(transactionID)-\(productID)" }

    var maskedTransactionID: String {
        "••••\(transactionID.suffix(6))"
    }

    var productDisplayName: String {
        switch productID {
        case "com.writingshedpro.prosewriter": return "Prose Writer"
        case "com.writingshedpro.poetrywriter": return "Poetry Writer"
        case "com.writingshedpro.fictionwriter": return "Fiction Writer"
        case "com.writingshedpro.dramawriter": return "Drama Writer"
        case "com.writingshedpro.allinbundle": return "All-in Bundle"
        case "com.writingshedpro.trial10day": return "10-day Trial"
        case "com.writingshedpro.fullaccess": return "Full Access"
        case "com.writingshedpro.manuscriptanalyst": return "Manuscript Analyst"
        default: return productID
        }
    }

    var categoryDisplayName: String {
        if isResolved {
            return "Resolved"
        }
        return category == "appleRejected" ? "Apple Rejected" : "Temporary Failure"
    }

    var lastSeenDate: Date {
        Date(timeIntervalSince1970: lastSeenAt / 1000)
    }
}
