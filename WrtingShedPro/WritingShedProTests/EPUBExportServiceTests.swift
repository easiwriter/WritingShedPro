import XCTest
import UIKit
@testable import Writing_Shed_Pro

final class EPUBExportServiceTests: XCTestCase {
    func testCleanHTMLForEPUBSelfClosesImageBeforeClosingSpan() {
        let html = """
        <p><span><img src="file:///Attachment.tiff" alt="Attachment.tiff"> <span> </span></span></p>
        """

        let result = EPUBExportService.cleanHTMLForEPUB(html)

        XCTAssertTrue(result.contains("<img src=\"file:///Attachment.tiff\" alt=\"Attachment.tiff\" />"))
        XCTAssertFalse(result.contains("alt=\"Attachment.tiff\">"))
    }

    func testPackageEmbeddedImagesConvertsDataURIToPackagedPNG() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10))
        let image = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 10))
        }
        let jpegData = try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
        let html = """
        <p>Before<img src="data:image/png;base64,\(jpegData.base64EncodedString())" alt="Test" />After</p>
        """

        let result = try EPUBExportService.packageEmbeddedImages(in: html)

        XCTAssertEqual(result.images.count, 1)
        XCTAssertTrue(result.html.contains("src=\"images/image0.png\""))
        XCTAssertFalse(result.html.contains("data:image/"))
        XCTAssertEqual(
            result.images[0].prefix(8),
            Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
    }

    func testPackageEmbeddedImagesPreservesDocumentOrder() throws {
        let first = try XCTUnwrap(makeImage(color: .red).pngData())
        let second = try XCTUnwrap(makeImage(color: .blue).pngData())
        let html = """
        <img src="data:image/png;base64,\(first.base64EncodedString())" />
        <img src="data:image/png;base64,\(second.base64EncodedString())" />
        """

        let result = try EPUBExportService.packageEmbeddedImages(in: html)

        XCTAssertTrue(result.html.contains("src=\"images/image0.png\""))
        XCTAssertTrue(result.html.contains("src=\"images/image1.png\""))
        XCTAssertEqual(result.images.count, 2)
    }

    func testPackageEmbeddedImagesReplacesNativeAttachmentURL() throws {
        let image = makeImage(color: .green)
        let attachment = ImageAttachment()
        attachment.image = image
        attachment.imageData = try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
        let attributedString = NSAttributedString(attachment: attachment)
        let html = """
        <p><img src="file:///Attachment_1.tiff" alt="Attachment_1.tiff" /></p>
        """

        let result = try EPUBExportService.packageEmbeddedImages(
            in: html,
            attachmentsFrom: attributedString
        )

        XCTAssertEqual(result.images.count, 1)
        XCTAssertTrue(result.html.contains("src=\"images/image0.png\""))
        XCTAssertFalse(result.html.contains("file:///Attachment_1.tiff"))
        XCTAssertEqual(
            result.images[0].prefix(8),
            Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
    }

    func testPackageEmbeddedImagesAddsEscapedCaption() throws {
        let image = makeImage(color: .green)
        let attachment = ImageAttachment()
        attachment.image = image
        attachment.imageData = try XCTUnwrap(image.pngData())
        attachment.updateCaption(
            hasCaption: true,
            prefix: "Figure",
            text: "Fish & Chips <Draft>",
            style: nil
        )
        let attributedString = NSAttributedString(attachment: attachment)
        let html = """
        <p><img src="file:///Attachment_1.tiff" alt="Attachment_1.tiff" /></p>
        """

        let result = try EPUBExportService.packageEmbeddedImages(
            in: html,
            attachmentsFrom: attributedString
        )

        XCTAssertTrue(
            result.html.contains(
                "<span class=\"image-caption\">Figure Fish &amp; Chips &lt;Draft&gt;</span>"
            )
        )
    }

    func testPackageEmbeddedImagesReplacesExistingHTMLCaption() throws {
        let image = makeImage(color: .green)
        let imageData = try XCTUnwrap(image.pngData())
        let attachment = ImageAttachment()
        attachment.image = image
        attachment.imageData = imageData
        attachment.updateCaption(
            hasCaption: true,
            prefix: "Figure",
            text: "New caption",
            style: nil
        )
        let attributedString = NSAttributedString(attachment: attachment)
        let html = """
        <p><img src="data:image/png;base64,\(imageData.base64EncodedString())" alt="Image" /><p class="image-caption">Old caption</p></p>
        """

        let result = try EPUBExportService.packageEmbeddedImages(
            in: html,
            attachmentsFrom: attributedString
        )

        XCTAssertFalse(result.html.contains("Old caption"))
        XCTAssertTrue(
            result.html.contains(
                "<span class=\"image-caption\">Figure New caption</span>"
            )
        )
        XCTAssertEqual(
            result.html.components(separatedBy: "class=\"image-caption\"").count - 1,
            1
        )
    }

    func testPackageEmbeddedImagesNumbersCaptionsFromStyleSheet() throws {
        let styleSheet = StyleSheet(name: "Test")
        let captionStyle = TextStyleModel(
            name: "caption",
            displayName: "Caption",
            numberFormat: .decimal
        )
        captionStyle.styleSheet = styleSheet
        styleSheet.textStyles = [captionStyle]

        let firstAttachment = makeCaptionedAttachment(text: "First")
        let secondAttachment = makeCaptionedAttachment(text: "Second")
        let attributedString = NSMutableAttributedString(attachment: firstAttachment)
        attributedString.append(NSAttributedString(string: "\n"))
        attributedString.append(NSAttributedString(attachment: secondAttachment))
        let html = """
        <p><img src="file:///Attachment_1.tiff" /></p>
        <p><img src="file:///Attachment_2.tiff" /></p>
        """

        let result = try EPUBExportService.packageEmbeddedImages(
            in: html,
            attachmentsFrom: attributedString,
            styleSheet: styleSheet
        )

        XCTAssertTrue(result.html.contains("<span class=\"image-caption\">Figure 1. First</span>"))
        XCTAssertTrue(result.html.contains("<span class=\"image-caption\">Figure 2. Second</span>"))
    }

    func testPackageEmbeddedImagesRejectsUnresolvedAttachmentURL() {
        let html = """
        <p><img src="file:///Attachment.tiff" alt="Attachment.tiff" /></p>
        """

        XCTAssertThrowsError(try EPUBExportService.packageEmbeddedImages(in: html))
    }

    func testFootnoteAttachmentBecomesSemanticEPUBFootnote() throws {
        let attachmentID = UUID()
        let attachment = FootnoteAttachment(footnoteID: attachmentID, number: 1)
        let attributedString = NSMutableAttributedString(string: "Before")
        attributedString.append(NSAttributedString(attachment: attachment))
        attributedString.append(NSAttributedString(string: " after"))
        let footnote = ManuscriptFootnote(
            attachmentID: attachmentID,
            text: "Fish & Chips <Draft>",
            number: 1,
            characterPosition: 6
        )

        let prepared = EPUBExportService.replaceFootnoteAttachments(
            in: attributedString,
            footnotes: [footnote]
        )
        let html = try HTMLExportService.exportToHTML(
            prepared.attributedString,
            filename: "Footnote Test",
            includeStyles: false
        )
        let result = EPUBExportService.applyFootnotes(
            to: html,
            references: prepared.references
        )

        XCTAssertFalse(result.contains("Attachment.tiff"))
        XCTAssertTrue(result.contains("epub:type=\"noteref\""))
        XCTAssertTrue(result.contains("epub:type=\"footnote\""))
        XCTAssertTrue(result.contains("Fish &amp; Chips &lt;Draft&gt;"))
        XCTAssertTrue(result.contains("href=\"#fnref-\(attachmentID.uuidString.lowercased())\""))
    }

    func testFootnoteWithoutModelTextStillExportsMarkerWithoutAttachmentURL() throws {
        let attachment = FootnoteAttachment(footnoteID: UUID(), number: 2)
        let prepared = EPUBExportService.replaceFootnoteAttachments(
            in: NSAttributedString(attachment: attachment),
            footnotes: []
        )
        let html = try HTMLExportService.exportToHTML(
            prepared.attributedString,
            filename: "Footnote Test",
            includeStyles: false
        )
        let result = EPUBExportService.applyFootnotes(
            to: html,
            references: prepared.references
        )

        XCTAssertFalse(result.contains("Attachment.tiff"))
        XCTAssertTrue(result.contains("class=\"footnote-marker\""))
        XCTAssertFalse(result.contains("epub:type=\"noteref\""))
        XCTAssertFalse(result.contains("epub:type=\"footnote\""))
    }

    private func makeCaptionedAttachment(text: String) -> ImageAttachment {
        let image = makeImage(color: .blue)
        let attachment = ImageAttachment()
        attachment.image = image
        attachment.imageData = image.pngData()
        attachment.updateCaption(
            hasCaption: true,
            prefix: "Figure",
            text: text,
            style: "caption"
        )
        return attachment
    }

    private func makeImage(color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10))
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
    }
}
