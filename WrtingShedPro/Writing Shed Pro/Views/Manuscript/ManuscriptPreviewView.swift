//
//  ManuscriptPreviewView.swift
//  Writing Shed Pro
//
//  In-app PDF preview for assembled manuscripts.
//  Displays a rendered PDF using PDFKit.
//  Supports async generation — shows a progress indicator while the PDF is being built.
//

import SwiftUI
import PDFKit
import CoreGraphics

/// In-app PDF viewer for manuscript preview.
/// Pass `pdfData` for immediate display, or `pdfGenerator` for async background generation.
struct ManuscriptPreviewView: View {
    /// Pre-generated PDF data (shown immediately)
    let pdfData: Data?
    let title: String
    /// Optional async generator — called when pdfData is nil to build the PDF in the background.
    /// The closure receives a progress callback: (fraction 0–1, display text).
    var pdfGenerator: (@MainActor (@escaping (Double, String) -> Void) async -> Data?)? = nil
    
    /// Explicit binding to dismiss on Catalyst where @Environment(\.dismiss)
    /// can fail inside NavigationStack within a .sheet.
    @Binding var isPresented: Bool
    
    @Environment(\.dismiss) private var dismiss
    @State private var generatedData: Data?
    @State private var generatedPageURLs: [URL] = []
    @State private var isGenerating = false
    @State private var generationFailed = false
    @State private var progressFraction: Double = 0
    @State private var progressText: String = ""
    @State private var currentPageIndex = 0
    @State private var pageCount = 0
    
    /// Convenience init without binding (uses dismiss() only — works on iOS, may not on Catalyst)
    init(pdfData: Data?, title: String, pdfGenerator: (@MainActor (@escaping (Double, String) -> Void) async -> Data?)? = nil) {
        self.pdfData = pdfData
        self.title = title
        self.pdfGenerator = pdfGenerator
        self._isPresented = .constant(true)
    }
    
    /// Init with explicit isPresented binding (reliable on all platforms)
    init(pdfData: Data?, title: String, isPresented: Binding<Bool>, pdfGenerator: (@MainActor (@escaping (Double, String) -> Void) async -> Data?)? = nil) {
        self.pdfData = pdfData
        self.title = title
        self.pdfGenerator = pdfGenerator
        self._isPresented = isPresented
    }
    
    /// The data to display — either pre-supplied or async-generated
    private var displayData: Data? {
        pdfData ?? generatedData
    }
    
    private func dismissPreview() {
        // On Mac Catalyst, SwiftUI's dismiss() and isPresented binding can both fail
        // when a UIKit view (PDFView) is embedded. Fall through to UIKit dismissal.
        
        // First try: SwiftUI binding
        isPresented = false
        dismiss()
        dismissPresentedSheetOnCatalyst()
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if !generatedPageURLs.isEmpty {
                    VStack(spacing: 0) {
                        CoreGraphicsPDFPageView(url: generatedPageURLs[currentPageIndex])
                            .id(generatedPageURLs[currentPageIndex])
                            .previewPageSwipe(totalPages: generatedPageURLs.count) {
                                goToPreviousPage()
                            } nextPage: {
                                goToNextPage(totalPages: generatedPageURLs.count)
                            }
                            .ignoresSafeArea(edges: .bottom)

                        Divider()
                        pageNavigationControls(totalPages: generatedPageURLs.count)
                    }
                } else if let data = displayData {
                    #if targetEnvironment(macCatalyst)
                    PDFKitView(data: data)
                        .ignoresSafeArea(edges: .bottom)
                    #else
                    VStack(spacing: 0) {
                        PDFKitView(
                            data: data,
                            currentPageIndex: currentPageIndex
                        ) { count in
                            pageCount = count
                            currentPageIndex = min(currentPageIndex, max(0, count - 1))
                        }
                        .previewPageSwipe(totalPages: pageCount) {
                            goToPreviousPage()
                        } nextPage: {
                            goToNextPage(totalPages: pageCount)
                        }
                        .ignoresSafeArea(edges: .bottom)

                        Divider()
                        pageNavigationControls(totalPages: pageCount)
                    }
                    #endif
                } else if generationFailed {
                    ContentUnavailableView {
                        Label(NSLocalizedString("manuscript.error.exportFailedGeneric", comment: "Failed"), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(NSLocalizedString("manuscript.preview.generationFailed", comment: "Could not generate the manuscript preview."))
                    }
                } else {
                    VStack(spacing: 20) {
                        ProgressView(value: progressFraction)
                            .frame(width: 200)
                            .animation(.linear(duration: 0.3), value: progressFraction)
                        Text(progressText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(NSLocalizedString("button.done", comment: "Done")) {
                        dismissPreview()
                    }
                }
            }
        }
        .task {
            guard pdfData == nil, let generator = pdfGenerator else { return }
            isGenerating = true
            progressText = NSLocalizedString("manuscript.preview.generating", comment: "Generating preview…")
            let data = await generator { fraction, text in
                DispatchQueue.main.async {
                    self.progressFraction = fraction
                    self.progressText = text
                }
            }
            isGenerating = false
            if let data {
                currentPageIndex = 0
                pageCount = 0
                #if targetEnvironment(macCatalyst)
                generatedData = data
                #else
                if let pageURLs = Self.createTemporaryPageFiles(from: data) {
                    generatedPageURLs = pageURLs
                } else {
                    generationFailed = true
                }
                #endif
            } else {
                generationFailed = true
            }
        }
        .onDisappear {
            Self.removeTemporaryPageFiles(generatedPageURLs)
            generatedPageURLs = []
        }
    }

    private func pageNavigationControls(totalPages: Int) -> some View {
        HStack {
            Button {
                goToPreviousPage()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(currentPageIndex == 0)
            .accessibilityLabel(
                NSLocalizedString(
                    "manuscript.preview.previousPage",
                    comment: "Previous manuscript preview page"
                )
            )

            Spacer()

            Text("\(currentPageIndex + 1) / \(max(totalPages, 1))")
                .monospacedDigit()

            Spacer()

            Button {
                goToNextPage(totalPages: totalPages)
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(totalPages == 0 || currentPageIndex >= totalPages - 1)
            .accessibilityLabel(
                NSLocalizedString(
                    "manuscript.preview.nextPage",
                    comment: "Next manuscript preview page"
                )
            )
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func goToPreviousPage() {
        guard currentPageIndex > 0 else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            currentPageIndex -= 1
        }
    }

    private func goToNextPage(totalPages: Int) {
        guard totalPages > 0, currentPageIndex < totalPages - 1 else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            currentPageIndex += 1
        }
    }

    private static func createTemporaryPageFiles(from data: Data) -> [URL]? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              document.numberOfPages > 0 else {
            return nil
        }

        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("manuscript-preview-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
        } catch {
            #if DEBUG
            print("❌ [ManuscriptPreview] Could not create preview directory: \(error)")
            #endif
            return nil
        }

        var pageURLs: [URL] = []
        for pageNumber in 1...document.numberOfPages {
            let pageURL: URL? = autoreleasepool {
                guard let page = document.page(at: pageNumber) else { return nil }
                let pageURL = directoryURL.appendingPathComponent(
                    String(format: "page-%06d.pdf", pageNumber)
                )
                var mediaBox = page.getBoxRect(.mediaBox)
                guard let consumer = CGDataConsumer(url: pageURL as CFURL),
                      let context = CGContext(
                        consumer: consumer,
                        mediaBox: &mediaBox,
                        nil
                      ) else {
                    return nil
                }

                context.beginPDFPage(nil)
                let transform = page.getDrawingTransform(
                    .mediaBox,
                    rect: mediaBox,
                    rotate: 0,
                    preserveAspectRatio: true
                )
                context.concatenate(transform)
                context.drawPDFPage(page)
                context.endPDFPage()
                context.closePDF()
                return pageURL
            }
            guard let pageURL else {
                removeTemporaryDirectory(at: directoryURL)
                return nil
            }
            pageURLs.append(pageURL)
        }

        return pageURLs
    }

    private static func removeTemporaryPageFiles(_ pageURLs: [URL]) {
        guard let directoryURL = pageURLs.first?.deletingLastPathComponent() else { return }
        removeTemporaryDirectory(at: directoryURL)
    }

    private static func removeTemporaryDirectory(at directoryURL: URL) {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: directoryURL)
        } catch {
            #if DEBUG
            print("❌ [ManuscriptPreview] Could not remove preview pages: \(error)")
            #endif
        }
    }
}

private extension View {
    func previewPageSwipe(
        totalPages: Int,
        previousPage: @escaping () -> Void,
        nextPage: @escaping () -> Void
    ) -> some View {
        #if targetEnvironment(macCatalyst)
        return self
        #else
        return gesture(
            DragGesture(minimumDistance: 40)
                .onEnded { value in
                    guard totalPages > 1 else { return }

                    let horizontalDistance = abs(value.translation.width)
                    let verticalDistance = abs(value.translation.height)
                    guard horizontalDistance > verticalDistance else { return }

                    if value.translation.width < 0 {
                        nextPage()
                    } else {
                        previousPage()
                    }
                }
        )
        #endif
    }
}

// MARK: - PDFKit UIViewRepresentable

/// Wraps PDFKit's PDFView for use in SwiftUI
struct PDFKitView: UIViewRepresentable {
    let data: Data
    var currentPageIndex: Int = 0
    var onPageCountChanged: (Int) -> Void = { _ in }

    final class Coordinator {
        var displayedData: Data?
        var displayedPageIndex: Int?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.backgroundColor = UIColor.systemGroupedBackground

        #if targetEnvironment(macCatalyst)
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        #else
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        #endif

        setDocument(on: pdfView, coordinator: context.coordinator)
        return pdfView
    }
    
    func updateUIView(_ pdfView: PDFView, context: Context) {
        if context.coordinator.displayedData != data {
            setDocument(on: pdfView, coordinator: context.coordinator)
        }
        displayRequestedPage(on: pdfView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ pdfView: PDFView, coordinator: Coordinator) {
        pdfView.document = nil
        coordinator.displayedData = nil
        coordinator.displayedPageIndex = nil
    }

    private func setDocument(on pdfView: PDFView, coordinator: Coordinator) {
        guard let document = PDFDocument(data: data) else { return }
        coordinator.displayedData = data
        coordinator.displayedPageIndex = nil
        pdfView.document = document
        let documentPageCount = document.pageCount
        DispatchQueue.main.async {
            onPageCountChanged(documentPageCount)
        }
        displayRequestedPage(on: pdfView, coordinator: coordinator)
    }

    private func displayRequestedPage(on pdfView: PDFView, coordinator: Coordinator) {
        guard coordinator.displayedPageIndex != currentPageIndex,
              let document = pdfView.document,
              currentPageIndex >= 0,
              currentPageIndex < document.pageCount,
              let page = document.page(at: currentPageIndex) else {
            return
        }
        pdfView.go(to: page)
        coordinator.displayedPageIndex = currentPageIndex
    }
}

private struct CoreGraphicsPDFPageView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFPageDrawingView {
        PDFPageDrawingView(url: url)
    }

    func updateUIView(_ pageView: PDFPageDrawingView, context: Context) {
        pageView.setURL(url)
    }

    final class PDFPageDrawingView: UIView {
        private var url: URL
        private var document: CGPDFDocument?

        init(url: URL) {
            self.url = url
            super.init(frame: .zero)
            backgroundColor = .systemGroupedBackground
            isOpaque = true
            loadDocument()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func setURL(_ newURL: URL) {
            guard url != newURL else { return }
            url = newURL
            loadDocument()
            setNeedsDisplay()
        }

        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext(),
                  let page = document?.page(at: 1) else {
                return
            }

            context.saveGState()
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            let transform = page.getDrawingTransform(
                .mediaBox,
                rect: bounds.insetBy(dx: 8, dy: 8),
                rotate: 0,
                preserveAspectRatio: true
            )
            context.concatenate(transform)
            context.drawPDFPage(page)
            context.restoreGState()
        }

        private func loadDocument() {
            document = CGPDFDocument(url as CFURL)
        }
    }
}
