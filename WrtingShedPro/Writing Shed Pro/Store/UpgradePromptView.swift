//
//  UpgradePromptView.swift
//  Writing Shed Pro
//
//  Created by Keith Lander on 01/02/2026.
//

import SwiftUI
import StoreKit

/// A reusable view for showing upgrade prompts when users hit free tier limits.
/// Displays context-specific messaging and provides path to purchase.
@available(macCatalyst 15, macOS 14.4, iOS 17.4, *)
struct UpgradePromptView: View {
    let reason: UpgradePromptReason
    @Binding var isPresented: Bool
    var onPurchaseCompleted: (() -> Void)?
    
    /// State for showing the store
    @State private var showStore = false

    private var isNewPurchaseModel: Bool {
        EntitlementManager.shared.purchaseModel == .trialAndFullAccess
    }

    private var targetProduct: WSPProduct {
        .fullAccess
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // Icon
            Image(systemName: iconName)
                .font(.system(size: 32))
                .foregroundStyle(iconGradient)
            
            // Title
            Text(NSLocalizedString("iap.readOnly.title", comment: "Full Access required"))
                .font(.title2)
                .fontWeight(.semibold)
            
            // Message
            Text(isNewPurchaseModel ? NSLocalizedString("iap.readOnly.message", comment: "Trial expired read-only message") : NSLocalizedString("iap.fullAccess.legacyMessage", comment: "Legacy feature requires Full Access"))
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            
            // Benefit highlight
            VStack(alignment: .leading, spacing: 8) {
                benefitRow(icon: "folder.badge.gearshape", textKey: "iap.fullAccess.benefit.organize")
                benefitRow(icon: "rectangle.stack", textKey: "iap.fullAccess.benefit.plan")
                benefitRow(icon: "doc.on.doc", textKey: "iap.fullAccess.benefit.manuscript")
                benefitRow(icon: "paperplane", textKey: "iap.fullAccess.benefit.submissions")
                benefitRow(icon: "square.and.arrow.up", textKey: "iap.fullAccess.benefit.export")
            }
            .padding()
            .background(Color(uiColor: .secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            
            Spacer()
            
            // Buttons
            VStack(spacing: 12) {
                Button {
                    showStore = true
                } label: {
                    Text(
                        NSLocalizedString("iap.fullAccess.unlock", comment: "Unlock Full Access")
                    )
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(productColor)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                Button("Not Now") {
                    isPresented = false
                }
                .foregroundColor(.secondary)
            }
            .padding(.bottom)
        }
        .padding()
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear {
            recordFunnelEvent(.paywallViewed)
        }
        .fullScreenCover(isPresented: $showStore) {
            StoreView(
                highlightedProduct: targetProduct,
                autoPurchaseProduct: targetProduct
            )
        }
        .onChange(of: showStore) { _, isShowing in
            // When store closes, refresh entitlements and check if purchase succeeded
            if !isShowing {
                Task {
                    await EntitlementManager.shared.refreshEntitlements()
                    await MainActor.run {
                        if EntitlementManager.shared.isProjectTypeUnlocked(reason.projectType) {
                            // User purchased! Dismiss the upgrade prompt and notify caller
                            isPresented = false
                            onPurchaseCompleted?()
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Helper Views
    
    private func benefitRow(icon: String, textKey: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(productColor)
                .frame(width: 24)
            Text(NSLocalizedString(textKey, comment: "Full Access benefit"))
                .font(.subheadline)
        }
    }

    private func recordFunnelEvent(_ event: TrialFunnelEvent) {
        Task {
            await SalesReporter.TrialTelemetryReporter.shared.recordFunnelEvent(
                event,
                isTrialAndFullAccess: isNewPurchaseModel
            )
        }
    }
    
    // MARK: - Styling
    
    private var iconName: String {
        if isNewPurchaseModel {
            return "lock.fill"
        }
        switch reason {
        case .projectLimit:
            return "folder.badge.plus"
        case .journalLimit:
            return "book.closed"
        case .fileLimit:
            return "doc.badge.plus"
        case .exportBlocked:
            return "square.and.arrow.up.trianglebadge.exclamationmark"
        case .printBlocked:
            return "printer.dotmatrix"
        case .conversionBlocked:
            return "arrow.triangle.2.circlepath"
        }
    }
    
    private var iconGradient: LinearGradient {
        LinearGradient(
            colors: [productColor, productColor.opacity(0.6)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    private var productColor: Color {
        if isNewPurchaseModel {
            return .green
        }
        switch reason.projectType {
        case .blank:
            return .gray
        case .prose:
            return .blue
        case .poetry:
            return .purple
        case .fiction:
            return .orange
        case .drama:
            return .red
        }
    }

}

// MARK: - Alert Modifier for Upgrade Prompts

@available(macCatalyst 15, macOS 14.4, iOS 17.4, *)
extension View {
    /// Shows an upgrade prompt alert when a free tier limit is hit
    func upgradePrompt(reason: Binding<UpgradePromptReason?>, onPurchaseCompleted: (() -> Void)? = nil) -> some View {
        self.sheet(item: reason) { promptReason in
            UpgradePromptView(
                reason: promptReason,
                isPresented: Binding(
                    get: { reason.wrappedValue != nil },
                    set: { if !$0 { reason.wrappedValue = nil } }
                ),
                onPurchaseCompleted: onPurchaseCompleted
            )
        }
    }
}

// MARK: - Identifiable Conformance

@available(macCatalyst 15, macOS 14.4, iOS 17.4, *)
extension UpgradePromptReason: Identifiable {
    var id: String {
        switch self {
        case .projectLimit(let type):
            return "projectLimit-\(type.rawValue)"
        case .journalLimit:
            return "journalLimit"
        case .fileLimit(let type):
            return "fileLimit-\(type.rawValue)"
        case .exportBlocked(let type):
            return "exportBlocked-\(type.rawValue)"
        case .printBlocked(let type):
            return "printBlocked-\(type.rawValue)"
        case .conversionBlocked(let type):
            return "conversionBlocked-\(type.rawValue)"
        }
    }
}
