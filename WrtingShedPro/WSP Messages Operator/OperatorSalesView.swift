import SwiftUI

struct OperatorSalesView: View {
    @State private var service = OperatorSalesService()
    @State private var showClearVerificationConfirmation = false
    @Bindable var settings: OperatorSettingsStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Endpoint", text: $settings.endpoint)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Admin API Token", text: $settings.token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Connection")
                }

                Section {
                    Picker("Range", selection: Binding(
                        get: { service.selectedRange },
                        set: { newValue in
                            service.selectedRange = newValue
                            Task {
                                await service.fetch(range: newValue, settings: settings)
                            }
                        }
                    )) {
                        ForEach(OperatorSalesRange.allCases) { range in
                            Text(range.displayName).tag(range)
                        }
                    }
                } header: {
                    Text("Trend Range")
                }

                Section {
                    if service.appDownloads.isEmpty && !service.isLoading {
                        Text("No app download reports imported for this range")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(service.appDownloads) { record in
                            metricRow(record.displayName, value: record.downloads)
                        }
                        metricRow("Total Downloads", value: service.totalAppDownloads)
                            .fontWeight(.semibold)
                    }
                } header: {
                    Text("App Downloads")
                } footer: {
                    Text("Free Writing Shed Pro downloads reported by Apple for the selected rolling range.")
                }

                Section {
                    if service.isLoading {
                        ProgressView()
                    }

                    if service.appleSales.isEmpty && !service.isLoading {
                        Text(
                            service.appleSalesStatus?.isConfigured == false
                                ? "Apple Sales and Trends is not configured"
                                : "No Apple purchase reports imported for this range"
                        )
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(service.appleSales) { sale in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(sale.displayName)
                                    .fontWeight(.semibold)
                                metricRow("Purchases", value: sale.purchases)
                                metricRow("Refunds", value: sale.refunds)
                                metricRow("Net Purchases", value: sale.netPurchases)
                            }
                        }

                        metricRow("Total Purchases", value: service.totalApplePurchases)
                        metricRow("Total Refunds", value: service.totalAppleRefunds)
                        metricRow("Total Net Purchases", value: service.totalAppleNetPurchases)
                            .fontWeight(.semibold)
                    }

                    Button("Sync Apple Reports") {
                        Task {
                            await service.syncAppleSales(settings: settings)
                        }
                    }
                    .disabled(
                        service.isLoading
                            || service.appleSalesStatus?.isConfigured == false
                    )

                    if let status = service.appleSalesStatus, status.importedDays > 0 {
                        Text("\(status.importedDays) daily report\(status.importedDays == 1 ? "" : "s") imported")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Apple Purchases & Refunds")
                } footer: {
                    Text("Authoritative Sales and Trends reports from Apple. Studio totals include earlier Writer purchases using the same product IDs. Purchases and refunds are shown separately. Apple publishes daily reports the following day.")
                }

                Section {
                    if let metrics = service.trialMetrics {
                        if metrics.isAvailable == false {
                            Text("Trial lifecycle telemetry was not collected for this range")
                                .foregroundStyle(.secondary)
                        } else {
                            metricRow("Trials Started", value: metrics.starts)
                            metricRow("Scheduled 10-Day Ends", value: metrics.scheduledEnds)
                            metricRow("Observed Expiries", value: metrics.observedExpiries)
                            metricRow("Converted to Full Access", value: metrics.conversions)
                            metricRow("Active at Period End", value: metrics.activeAtMonthEnd)
                        }
                    } else if !service.isLoading {
                        Text("No trial telemetry available")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Legacy Free Trials")
                } footer: {
                    if service.trialMetrics?.isPartial == true {
                        Text("Historical data: version 24 has no core app trial. Partial lifecycle coverage also uses verified StoreKit trial transactions; observed expiries are available only from 9 November 2026.")
                    } else {
                        Text("Historical data: version 24 has no core app trial. Totals combine verified StoreKit transactions with anonymous lifecycle reports without double-counting.")
                    }
                }

                Section {
                    if service.trialFunnel.isEmpty && !service.isLoading {
                        Text("No activation telemetry available for this range")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(service.trialFunnel) { stage in
                            metricRow(stage.displayName, value: stage.participants)
                        }
                    }
                } header: {
                    Text("Legacy Trial Activation Funnel")
                } footer: {
                    Text("Historical trial participants who reached each stage. Version 24 does not report a core trial funnel. Events contain no writing, filenames, Apple ID, or personal information.")
                }

                Section {
                    if service.sortedSales.isEmpty && !service.isLoading {
                        Text("No device transaction reports for this range")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(service.sortedSales) { sale in
                            metricRow(sale.displayName, value: sale.count)
                        }
                    }
                } header: {
                    Text("Device Transaction Telemetry")
                } footer: {
                    Text("Apple-verified transaction reports received from app launches. Legacy unverified reports are excluded. These are not authoritative sales totals and may be incomplete.")
                }

                Section {
                    if service.verificationFailures.isEmpty && !service.isLoading {
                        Text("No transaction verification failures")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(service.verificationFailures) { failure in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(failure.productDisplayName)
                                        .fontWeight(.semibold)
                                    Spacer()
                                    Text(failure.categoryDisplayName)
                                        .font(.caption)
                                        .foregroundStyle(
                                            failure.isResolved
                                                ? Color.secondary
                                                : failure.category == "appleRejected"
                                                    ? Color.red
                                                    : Color.orange
                                        )
                                }

                                Text(failure.reason)
                                    .font(.callout)

                                Text(
                                    "\(failure.maskedTransactionID) • HTTP \(failure.statusCode) • \(failure.attemptCount) attempt\(failure.attemptCount == 1 ? "" : "s")"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)

                                Text(failure.lastSeenDate, format: .dateTime)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }

                        Button("Clear Verification Diagnostics", role: .destructive) {
                            showClearVerificationConfirmation = true
                        }
                    }
                } header: {
                    Text("Transaction Verification")
                } footer: {
                    Text("Attempt counts are repeated reports of the same transaction, not numbers of sales. Apple Rejected indicates that Apple could not find or validate the production transaction. Temporary Failure indicates that Apple verification or the service was unavailable.")
                }
            }
            .navigationTitle("WSP Sales")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Refresh") {
                        Task {
                            await service.fetch(range: service.selectedRange, settings: settings)
                        }
                    }
                    .disabled(settings.token.isEmpty)
                }
            }
            .task {
                if !settings.token.isEmpty {
                    await service.fetch(settings: settings)
                }
            }
            .alert(
                "Error",
                isPresented: Binding(
                    get: { service.errorMessage != nil },
                    set: { if !$0 { service.errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { service.errorMessage = nil }
            } message: {
                Text(service.errorMessage ?? "")
            }
            .confirmationDialog(
                "Clear all verification diagnostics?",
                isPresented: $showClearVerificationConfirmation,
                titleVisibility: .visible
            ) {
                Button("Clear Diagnostics", role: .destructive) {
                    Task {
                        await service.clearVerificationFailures(settings: settings)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes diagnostic retry records only. It does not delete recorded sales.")
            }
        }
    }

    @ViewBuilder
    private func metricRow(_ title: String, value: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value, format: .number)
                .font(.headline)
                .monospacedDigit()
        }
    }
}
