//
//  ContactSupportView.swift
//  Writing Shed Pro
//
//  Contact support form — bug reports & feedback
//  Feature 019: Settings Menu
//  Feature 037: AI User Support — sends query to support service first
//

import SwiftUI
import MessageUI
import SwiftData

// MARK: - Mail Compose Representable

struct MailComposeView: UIViewControllerRepresentable {
    struct Attachment {
        let data: Data
        let mimeType: String
        let fileName: String
    }

    let recipients: [String]
    let subject: String
    let body: String
    var attachments: [Attachment] = []
    var onFinish: (MFMailComposeResult, Error?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients(recipients)
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        for attachment in attachments {
            vc.addAttachmentData(attachment.data, mimeType: attachment.mimeType, fileName: attachment.fileName)
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (MFMailComposeResult, Error?) -> Void
        init(onFinish: @escaping (MFMailComposeResult, Error?) -> Void) { self.onFinish = onFinish }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult,
                                   error: Error?) {
            controller.dismiss(animated: true) { self.onFinish(result, error) }
        }
    }
}

// MARK: - Contact Support View

struct ContactSupportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    private let onDismiss: (() -> Void)?

    private struct MailDraft: Identifiable {
        let id = UUID()
        let subject: String
        let body: String
        let attachments: [MailComposeView.Attachment]
    }

    enum PresentationMode {
        case full
        case questionOnly
        case feedbackOnly
    }

    enum ReportType: String, CaseIterable, Identifiable {
        case bug = "Bug Report"
        case suggestion = "Feedback"
        case question = "Question"
        var id: String { rawValue }
    }

    @State private var reportType: ReportType
    @State private var subject: String = ""
    @State private var details: String = ""
    @State private var stepsToReproduce: String = ""
    @State private var notARobot: Bool = false

    @State private var mailComposeDraft: MailDraft?
    @State private var fallbackMailDraft: MailDraft?
    @State private var showMailUnavailable = false
    @State private var showRobotAlert = false
    @State private var showValidationAlert = false
    @State private var validationMessage = ""
    @State private var showSupportResponse = false
    @State private var mailResultMessage: String?
    @State private var includeSyncDiagnostics = true

    // Robot-check: simple arithmetic challenge
    @State private var challengeA: Int = Int.random(in: 2...9)
    @State private var challengeB: Int = Int.random(in: 2...9)
    @State private var challengeAnswer: String = ""

    @State private var supportService = SupportService()
    private let presentationMode: PresentationMode

    private let supportEmail = "easiwriter@writing-shed.com"

    init(
        initialReportType: ReportType = .bug,
        presentationMode: PresentationMode = .full,
        initialSubject: String = "",
        initialDetails: String = "",
        initialIncludeSyncDiagnostics: Bool = true,
        onDismiss: (() -> Void)? = nil
    ) {
        _reportType = State(initialValue: initialReportType)
        _subject = State(initialValue: initialSubject)
        _details = State(initialValue: initialDetails)
        _includeSyncDiagnostics = State(initialValue: initialIncludeSyncDiagnostics)
        self.presentationMode = presentationMode
        self.onDismiss = onDismiss
    }

    var body: some View {
        let unavailableMessage: String = NSLocalizedString("support.mail.unavailable", comment: "")
        
        NavigationStack {
            Form {
                if presentationMode == .full {
                    typePickerSection
                }
                subjectSection
                detailsSection
                stepsSection
                robotCheckSection
                deviceInfoSection
                syncDiagnosticsSection
                privacyNoticeSection
            }
            .navigationTitle(NSLocalizedString("support.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "")) { closeSheet() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        attemptSend()
                    } label: {
                        if supportService.isLoading {
                            ProgressView()
                        } else {
                            Text(NSLocalizedString("support.send", comment: ""))
                        }
                    }
                    .disabled(subject.trimmingCharacters(in: .whitespaces).isEmpty ||
                              details.trimmingCharacters(in: .whitespaces).isEmpty ||
                              supportService.isLoading)
                }
            }
            .sheet(item: $mailComposeDraft) { draft in
                MailComposeView(
                    recipients: [supportEmail],
                    subject: draft.subject,
                    body: draft.body,
                    attachments: draft.attachments,
                    onFinish: handleMailResult
                )
            }
            .sheet(isPresented: $showSupportResponse) {
                if let response = supportService.response {
                    SupportResponseView(
                        responseText: response,
                        onDismiss: { closeSheet() },
                        onAskDeveloper: {
                            showSupportResponse = false
                            openEmailFlow()
                        }
                    )
                }
            }
            .alert(NSLocalizedString("support.mail.unavailableTitle", comment: ""),
                   isPresented: $showMailUnavailable) {
                Button(NSLocalizedString("support.mail.copyToClipboard", comment: "")) {
                    let draft = fallbackMailDraft ?? makeMailDraft()
                    UIPasteboard.general.string = "\(draft.subject)\n\n\(draft.body)"
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(unavailableMessage)
            }
            .alert(NSLocalizedString("support.robotCheck.failedTitle", comment: ""),
                   isPresented: $showRobotAlert) {
                Button("OK", role: .cancel) {
                    challengeA = Int.random(in: 2...9)
                    challengeB = Int.random(in: 2...9)
                    challengeAnswer = ""
                }
            } message: {
                Text(NSLocalizedString("support.robotCheck.failedMessage", comment: ""))
            }
            .alert(NSLocalizedString("support.validation.missingTitle", comment: ""),
                   isPresented: $showValidationAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(validationMessage)
            }
            .alert(NSLocalizedString("support.error.title", comment: ""),
                   isPresented: .init(
                       get: { supportService.errorMessage != nil },
                       set: { if !$0 { supportService.errorMessage = nil } }
                   )) {
                Button(NSLocalizedString("support.error.emailInstead", comment: "")) {
                    supportService.errorMessage = nil
                    openEmailFlow()
                }
                Button("OK", role: .cancel) {
                    supportService.errorMessage = nil
                }
            } message: {
                Text(supportService.errorMessage ?? "")
            }
            .alert(NSLocalizedString("support.mail.resultTitle", comment: ""),
                   isPresented: .init(
                       get: { mailResultMessage != nil },
                       set: { if !$0 { mailResultMessage = nil } }
                   )) {
                Button("OK", role: .cancel) { mailResultMessage = nil }
            } message: {
                Text(mailResultMessage ?? "")
            }
        }
    }

    private func closeSheet() {
        onDismiss?()
        dismiss()
        dismissPresentedSheetOnCatalyst()
    }

    // MARK: - Form Sections

    private var typePickerSection: some View {
        Section {
            Picker("Type", selection: $reportType) {
                ForEach(ReportType.allCases) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(NSLocalizedString("support.section.type", comment: ""))
        }
    }

    private var subjectSection: some View {
        Section {
            TextField(NSLocalizedString("support.subject.placeholder", comment: ""), text: $subject)
        } header: {
            Text(NSLocalizedString("support.section.subject", comment: ""))
        }
    }

    private var detailsSection: some View {
        Section {
            TextEditor(text: $details)
                .frame(minHeight: 120)
        } header: {
            switch reportType {
            case .bug:
                Text(NSLocalizedString("support.details.bugHeader", comment: ""))
            case .suggestion:
                Text(NSLocalizedString("support.details.suggestionHeader", comment: ""))
            case .question:
                Text(NSLocalizedString("support.details.questionHeader", comment: ""))
            }
        }
    }

    @ViewBuilder
    private var stepsSection: some View {
        if reportType == .bug {
            Section {
                TextEditor(text: $stepsToReproduce)
                    .frame(minHeight: 80)
            } header: {
                Text(NSLocalizedString("support.steps.header", comment: ""))
            }
        }
    }

    private var deviceInfoSection: some View {
        Section {
            HStack {
                Text(NSLocalizedString("support.device.label", comment: ""))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(deviceInfo)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            HStack {
                Text(NSLocalizedString("support.appVersion.label", comment: ""))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(appVersion)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(NSLocalizedString("support.section.systemInfo", comment: ""))
        } footer: {
            Text(NSLocalizedString("support.systemInfo.footer", comment: ""))
        }
    }

    private var privacyNoticeSection: some View {
        Section {
            Label {
                Text(NSLocalizedString("support.privacy.notice", comment: ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "lock.shield")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var syncDiagnosticsSection: some View {
        if presentationMode == .full && reportType == .bug {
            Section {
                Toggle(NSLocalizedString("support.syncDiagnostics.include", comment: ""), isOn: $includeSyncDiagnostics)
            } header: {
                Text(NSLocalizedString("support.section.syncDiagnostics", comment: ""))
            } footer: {
                Text(NSLocalizedString("support.syncDiagnostics.footer", comment: ""))
            }
        }
    }

    private var robotCheckSection: some View {
        Section {
            HStack {
                Text(String(format: NSLocalizedString("support.robotCheck.question", comment: ""),
                            challengeA, challengeB))
                Spacer()
                TextField(NSLocalizedString("support.robotCheck.answer", comment: ""),
                          text: $challengeAnswer)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 60)
            }
        } header: {
            Text(NSLocalizedString("support.section.robotCheck", comment: ""))
        }
    }

    // MARK: - Actions

    private func attemptSend() {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespaces)
        let trimmedDetails = details.trimmingCharacters(in: .whitespaces)

        if trimmedSubject.isEmpty || trimmedDetails.isEmpty {
            validationMessage = NSLocalizedString("support.validation.missingMessage", comment: "")
            showValidationAlert = true
            return
        }

        guard let answer = Int(challengeAnswer.trimmingCharacters(in: .whitespaces)),
              answer == challengeA + challengeB else {
            showRobotAlert = true
            return
        }

        // Only questions go through the AI support flow.
        // Bug reports and feedback should go directly to developer contact.
        guard reportType == .question else {
            openEmailFlow()
            return
        }

        // Submit to support service
        Task {
            let diagnosticsSnapshot = currentDiagnosticsSnapshot()

            await supportService.submitQuery(
                reportType: reportType.rawValue,
                subject: trimmedSubject,
                details: trimmedDetails,
                stepsToReproduce: stepsToReproduce,
                deviceInfo: deviceInfo,
                appVersion: appVersion,
                diagnosticsSnapshot: diagnosticsSnapshot
            )

            if supportService.response != nil {
                showSupportResponse = true
            }
            // If errorMessage is set, the alert binding handles it automatically
        }
    }

    private func openEmailFlow() {
        let draft = makeMailDraft()
        fallbackMailDraft = draft

        if MFMailComposeViewController.canSendMail() {
            mailComposeDraft = draft
        } else {
            showMailUnavailable = true
        }
    }

    private func handleMailResult(_ result: MFMailComposeResult, error: Error?) {
        switch result {
        case .sent:
            closeSheet()
        case .saved:
            mailResultMessage = NSLocalizedString("support.mail.saved", comment: "")
        case .failed:
            mailResultMessage = error?.localizedDescription ?? NSLocalizedString("support.mail.failed", comment: "")
        case .cancelled:
            break
        @unknown default:
            mailResultMessage = NSLocalizedString("support.mail.failed", comment: "")
        }
    }

    private func currentDiagnosticsSnapshot() -> String {
        guard presentationMode == .full,
              reportType == .bug,
              includeSyncDiagnostics else {
            return ""
        }
        return SupportDiagnosticsSnapshotBuilder.buildSnapshot(modelContext: modelContext)
    }

    // MARK: - Mail Content

    private var mailSubject: String {
        let prefix: String
        switch reportType {
        case .bug: prefix = "[Bug]"
        case .suggestion: prefix = "[Feedback]"
        case .question: prefix = "[Question]"
        }
        return "\(prefix) \(subject)"
    }

    private func makeMailDraft() -> MailDraft {
        let diagnosticsSnapshot = currentDiagnosticsSnapshot()
        return MailDraft(
            subject: mailSubject,
            body: makeMailBody(diagnosticsSnapshot: diagnosticsSnapshot),
            attachments: makeMailAttachments(diagnosticsSnapshot: diagnosticsSnapshot)
        )
    }

    private func makeMailBody(diagnosticsSnapshot: String) -> String {
        var body = """
        \(reportType.rawValue)
        ============================

        \(details)
        """

        if reportType == .bug && !stepsToReproduce.trimmingCharacters(in: .whitespaces).isEmpty {
            body += """


            Steps to Reproduce
            ----------------------------
            \(stepsToReproduce)
            """
        }

        body += """


        ----------------------------
        Device: \(deviceInfo)
        App Version: \(appVersion)
        """

        if includeSyncDiagnostics {
            body += """


            ----------------------------
            \(NSLocalizedString("support.syncDiagnostics.header", comment: ""))
            ----------------------------
            \(diagnosticsSnapshot)
            """
        }

        return body
    }

    private func makeMailAttachments(diagnosticsSnapshot: String) -> [MailComposeView.Attachment] {
        guard includeSyncDiagnostics,
              !diagnosticsSnapshot.isEmpty,
              let data = diagnosticsSnapshot.data(using: .utf8) else {
            return []
        }

        return [MailComposeView.Attachment(
            data: data,
            mimeType: "text/plain",
            fileName: "WritingShedPro-Diagnostics.txt"
        )]
    }

    // MARK: - Helpers

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var deviceInfo: String {
        #if targetEnvironment(macCatalyst)
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        return "Mac (Catalyst) — macOS \(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        #else
        return "\(UIDevice.current.model) — \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #endif
    }
}
