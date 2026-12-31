//
//  FootnoteInsertionHelperTests.swift
//  Writing Shed Pro Tests
//
//  Feature 015: Footnotes - Unit tests for FootnoteInsertionHelper
//

import XCTest
import SwiftData
import UIKit
@testable import Writing_Shed_Pro

@MainActor
final class FootnoteInsertionHelperTests: XCTestCase {
    
    var modelContext: ModelContext!
    var testVersion: Version!
    
    override func setUpWithError() throws {
        // Create in-memory model container
        let schema = Schema([
            FootnoteModel.self,
            Project.self,
            Folder.self,
            TextFile.self,
            Version.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        modelContext = ModelContext(container)
        
        testVersion = Version(content: "Test content")
        modelContext.insert(testVersion)
    }
    
    override func tearDownWithError() throws {
        // Clean up all footnotes
        let fetchDescriptor = FetchDescriptor<FootnoteModel>()
        let footnotes = try? modelContext.fetch(fetchDescriptor)
        footnotes?.forEach { modelContext.delete($0) }
        try? modelContext.save()
        
        modelContext = nil
        testVersion = nil
    }
    
    // MARK: - Insert Footnote Tests

    func testRestoresMissingFootnoteMarkerWithoutChangingTextOrFormatting() throws {
        let content = NSMutableAttributedString(string: "😀Title\u{FFFC}\nBody")
        let position = ("😀Title" as NSString).length
        content.addAttribute(.foregroundColor, value: UIColor.red, range: NSRange(location: 0, length: content.length))
        let footnote = FootnoteModel(version: testVersion, characterPosition: position, text: "Note", number: 1)

        let repaired = try XCTUnwrap(FootnoteInsertionHelper.restoringMissingMarkers(
            in: content, footnotes: [footnote], markerStyle: .numeric
        ))

        XCTAssertEqual(repaired.string, content.string)
        XCTAssertEqual(repaired.attribute(.foregroundColor, at: position, effectiveRange: nil) as? UIColor, .red)
        let marker = try XCTUnwrap(repaired.attribute(.attachment, at: position, effectiveRange: nil) as? FootnoteAttachment)
        XCTAssertEqual(marker.footnoteID, footnote.attachmentID)
        XCTAssertEqual(marker.number, 1)
        let decoded = AttributedStringSerializer.decode(AttributedStringSerializer.encode(repaired), text: repaired.string)
        XCTAssertEqual((decoded.attribute(.attachment, at: position, effectiveRange: nil) as? FootnoteAttachment)?.footnoteID, footnote.attachmentID)
    }

    func testDoesNotRepairAmbiguousOrUnmatchedPlaceholders() {
        let content = NSAttributedString(string: "A\u{FFFC}B")
        let first = FootnoteModel(version: testVersion, characterPosition: 1, text: "First", number: 1)
        let second = FootnoteModel(version: testVersion, characterPosition: 1, text: "Second", number: 2)

        XCTAssertNil(FootnoteInsertionHelper.restoringMissingMarkers(in: content, footnotes: [first, second], markerStyle: .numeric))
        XCTAssertNil(FootnoteInsertionHelper.restoringMissingMarkers(in: content, footnotes: [], markerStyle: .numeric))
        XCTAssertNil(FootnoteInsertionHelper.restoringMissingMarkers(
            in: NSAttributedString(string: "A\u{FFFC}B\u{FFFC}"), footnotes: [first], markerStyle: .numeric
        ))
    }

    func testDoesNotReuseExistingFootnoteAttachmentID() {
        let footnote = FootnoteModel(version: testVersion, characterPosition: 2, text: "Note", number: 1)
        let content = NSMutableAttributedString(attributedString: NSAttributedString(
            attachment: FootnoteAttachment(footnoteID: footnote.attachmentID, number: 1)
        ))
        content.append(NSAttributedString(string: "A\u{FFFC}"))

        XCTAssertNil(FootnoteInsertionHelper.restoringMissingMarkers(in: content, footnotes: [footnote], markerStyle: .numeric))
    }
    
    func testInsertFootnoteInAttributedString() throws {
        let originalText = NSAttributedString(string: "Hello World")
        let position = 5 // After "Hello"
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: position,
            footnoteText: "Test footnote",
            version: testVersion,
            context: modelContext
        )
        
        // Check that footnote was created
        XCTAssertEqual(footnote.text, "Test footnote")
        XCTAssertEqual(footnote.version?.id, testVersion.id)
        XCTAssertEqual(footnote.characterPosition, position)
        XCTAssertEqual(footnote.number, 1)
        
        // Check that attachment was inserted
        XCTAssertEqual(resultString.length, originalText.length + 1) // +1 for attachment
        
        // Verify attachment exists at correct position
        let attachment = resultString.attribute(
            .attachment,
            at: position,
            effectiveRange: nil
        ) as? FootnoteAttachment
        
        XCTAssertNotNil(attachment)
        XCTAssertEqual(attachment?.footnoteID, footnote.attachmentID)
        XCTAssertEqual(attachment?.number, 1)
    }
    
    func testInsertFootnoteAtStart() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 0,
            footnoteText: "Start footnote",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.characterPosition, 0)
        XCTAssertEqual(footnote.number, 1)
        XCTAssertEqual(resultString.length, 6) // 5 chars + 1 attachment
        
        // Attachment should be at position 0
        let attachment = resultString.attribute(.attachment, at: 0, effectiveRange: nil) as? FootnoteAttachment
        XCTAssertNotNil(attachment)
        XCTAssertEqual(attachment?.number, 1)
    }
    
    func testInsertFootnoteAtEnd() throws {
        let originalText = NSAttributedString(string: "Hello")
        let position = originalText.length
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: position,
            footnoteText: "End footnote",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.characterPosition, position)
        XCTAssertEqual(footnote.number, 1)
        XCTAssertEqual(resultString.length, 6)
        
        // Attachment should be at the end
        let attachment = resultString.attribute(.attachment, at: 5, effectiveRange: nil) as? FootnoteAttachment
        XCTAssertNotNil(attachment)
    }
    
    func testInsertMultipleFootnotes() throws {
        let originalText = NSAttributedString(string: "Hello World")
        
        // Insert first footnote
        let (afterFirst, footnote1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote1.number, 1)
        
        // Insert second footnote (adjust position for first attachment)
        let (final, footnote2) = FootnoteInsertionHelper.insertFootnote(
            in: afterFirst,
            at: 7, // After " W" including first attachment
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote2.number, 2)
        XCTAssertEqual(final.length, 13) // 11 chars + 2 attachments
        
        // Verify both attachments exist
        let attachment1 = final.attribute(.attachment, at: 5, effectiveRange: nil) as? FootnoteAttachment
        let attachment2 = final.attribute(.attachment, at: 7, effectiveRange: nil) as? FootnoteAttachment
        
        XCTAssertNotNil(attachment1)
        XCTAssertNotNil(attachment2)
        XCTAssertEqual(attachment1?.footnoteID, footnote1.attachmentID)
        XCTAssertEqual(attachment2?.footnoteID, footnote2.attachmentID)
        XCTAssertEqual(attachment1?.number, 1)
        XCTAssertEqual(attachment2?.number, 2)
    }

    func testSyncFootnotesWithMarkersUsesTextOrderAsSourceOfTruth() throws {
        let firstID = UUID()
        let secondID = UUID()

        let firstFootnote = FootnoteModel(
            version: testVersion,
            characterPosition: 50,
            attachmentID: firstID,
            text: "Original first",
            number: 1
        )
        let secondFootnote = FootnoteModel(
            version: testVersion,
            characterPosition: 10,
            attachmentID: secondID,
            text: "Original second",
            number: 1
        )
        modelContext.insert(firstFootnote)
        modelContext.insert(secondFootnote)

        let content = NSMutableAttributedString(string: "ABCD")
        let firstMarker = FootnoteAttachment(footnoteID: firstID, number: 1)
        let secondMarker = FootnoteAttachment(footnoteID: secondID, number: 1)
        content.insert(NSAttributedString(attachment: secondMarker), at: 3)
        content.insert(NSAttributedString(attachment: firstMarker), at: 1)

        let changed = FootnoteInsertionHelper.syncFootnotesWithMarkers(
            in: content,
            forVersion: testVersion,
            context: modelContext
        )

        XCTAssertTrue(changed)
        XCTAssertEqual(firstFootnote.number, 1)
        XCTAssertEqual(firstFootnote.characterPosition, 1)
        XCTAssertEqual(secondFootnote.number, 2)
        XCTAssertEqual(secondFootnote.characterPosition, 4)

        let firstAttachment = content.attribute(.attachment, at: 1, effectiveRange: nil) as? FootnoteAttachment
        let secondAttachment = content.attribute(.attachment, at: 4, effectiveRange: nil) as? FootnoteAttachment
        XCTAssertEqual(firstAttachment?.number, 1)
        XCTAssertEqual(secondAttachment?.number, 2)
    }

    func testInsertFootnoteDoesNotDeleteExistingModelWhenMarkerIsMissing() throws {
        let existingFootnote = FootnoteModel(
            version: testVersion,
            characterPosition: 0,
            attachmentID: UUID(),
            text: "Existing footnote",
            number: 1
        )
        modelContext.insert(existingFootnote)

        let originalText = NSAttributedString(string: "Hello World")
        let (_, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: "Visible footnote",
            version: testVersion,
            context: modelContext
        )

        XCTAssertEqual(footnote.number, 1)
        XCTAssertNotNil(FootnoteManager.shared.getFootnote(id: existingFootnote.id, context: modelContext))
    }
    
    func testInsertFootnotesOutOfOrder() throws {
        let originalText = NSAttributedString(string: "A B C D E")
        
        // Insert at position 6 (after "C ")
        let (afterFirst, footnote1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 6,
            footnoteText: "Second by position",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote1.number, 1)
        
        // Insert at position 2 (after "A ") - before the first footnote
        let (_, footnote2) = FootnoteInsertionHelper.insertFootnote(
            in: afterFirst,
            at: 2,
            footnoteText: "First by position",
            version: testVersion,
            context: modelContext
        )
        
        // Should be renumbered: footnote2 at position 2 becomes #1, footnote1 at position 6 becomes #2
        XCTAssertEqual(footnote2.number, 1)
        XCTAssertEqual(footnote1.number, 2)
    }
    
    // MARK: - Insert at Cursor Tests
    
    func testInsertFootnoteAtCursor() throws {
        let textView = UITextView()
        textView.text = "Hello World"
        textView.selectedRange = NSRange(location: 5, length: 0)
        
        let footnote = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "Cursor footnote",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertNotNil(footnote)
        XCTAssertEqual(footnote?.characterPosition, 5)
        XCTAssertEqual(footnote?.text, "Cursor footnote")
        XCTAssertEqual(footnote?.number, 1)
        
        // Verify attachment was inserted
        XCTAssertEqual(textView.textStorage.length, 12) // 11 chars + 1 attachment
        
        // Verify cursor moved after attachment
        XCTAssertEqual(textView.selectedRange.location, 6)
        XCTAssertEqual(textView.selectedRange.length, 0)
    }
    
    func testInsertFootnoteAtCursorStart() throws {
        let textView = UITextView()
        textView.text = "Hello"
        textView.selectedRange = NSRange(location: 0, length: 0)
        
        let footnote = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "Start",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertNotNil(footnote)
        XCTAssertEqual(footnote?.characterPosition, 0)
        
        // Cursor should move to position 1
        XCTAssertEqual(textView.selectedRange.location, 1)
    }
    
    func testInsertFootnoteAtCursorEnd() throws {
        let textView = UITextView()
        textView.text = "Hello"
        textView.selectedRange = NSRange(location: 5, length: 0)
        
        let footnote = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "End",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertNotNil(footnote)
        XCTAssertEqual(footnote?.characterPosition, 5)
        
        // Cursor should move to position 6
        XCTAssertEqual(textView.selectedRange.location, 6)
    }
    
    func testInsertMultipleFootnotesAtCursor() throws {
        let textView = UITextView()
        textView.text = "Hello World"
        
        // Insert first
        textView.selectedRange = NSRange(location: 5, length: 0)
        let footnote1 = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote1?.number, 1)
        XCTAssertEqual(textView.selectedRange.location, 6)
        
        // Insert second
        textView.selectedRange = NSRange(location: 8, length: 0)
        let footnote2 = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote2?.number, 2)
        XCTAssertEqual(textView.textStorage.length, 13) // 11 + 2 attachments
    }
    
    // MARK: - Footnote Numbering Tests
    
    func testFootnoteNumberingSequential() throws {
        let originalText = NSAttributedString(string: "A B C D E")
        
        let (after1, fn1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 2,
            footnoteText: "One",
            version: testVersion,
            context: modelContext
        )
        
        let (after2, fn2) = FootnoteInsertionHelper.insertFootnote(
            in: after1,
            at: 5,
            footnoteText: "Two",
            version: testVersion,
            context: modelContext
        )
        
        let (_, fn3) = FootnoteInsertionHelper.insertFootnote(
            in: after2,
            at: 8,
            footnoteText: "Three",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(fn1.number, 1)
        XCTAssertEqual(fn2.number, 2)
        XCTAssertEqual(fn3.number, 3)
    }
    
    func testFootnoteNumberingWithInsertionInMiddle() throws {
        let originalText = NSAttributedString(string: "A B C D E")
        
        // Create footnotes at positions 2 and 8
        let (after1, fn1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 2,
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        let (after2, fn3) = FootnoteInsertionHelper.insertFootnote(
            in: after1,
            at: 9, // Adjusted for first attachment
            footnoteText: "Third",
            version: testVersion,
            context: modelContext
        )
        
        // Insert in the middle at position 5
        let (_, fn2) = FootnoteInsertionHelper.insertFootnote(
            in: after2,
            at: 5,
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        // Should be renumbered by position
        XCTAssertEqual(fn1.number, 1) // Position 2
        XCTAssertEqual(fn2.number, 2) // Position 5
        XCTAssertEqual(fn3.number, 3) // Position 9
    }
    
    // MARK: - Bounds Checking Tests
    
    func testInsertFootnoteAtNegativePosition() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: -5,
            footnoteText: "Negative",
            version: testVersion,
            context: modelContext
        )
        
        // Should clamp to 0
        XCTAssertEqual(footnote.characterPosition, 0)
        XCTAssertEqual(resultString.length, 6)
    }
    
    func testInsertFootnoteBeyondLength() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 100,
            footnoteText: "Beyond",
            version: testVersion,
            context: modelContext
        )
        
        // Should clamp to length
        XCTAssertEqual(footnote.characterPosition, 5)
        XCTAssertEqual(resultString.length, 6)
    }
    
    // MARK: - Empty String Tests
    
    func testInsertFootnoteInEmptyString() throws {
        let originalText = NSAttributedString(string: "")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 0,
            footnoteText: "Empty",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.characterPosition, 0)
        XCTAssertEqual(footnote.number, 1)
        XCTAssertEqual(resultString.length, 1) // Just the attachment
    }
    
    func testInsertFootnoteInEmptyTextView() throws {
        let textView = UITextView()
        textView.text = ""
        textView.selectedRange = NSRange(location: 0, length: 0)
        
        let footnote = FootnoteInsertionHelper.insertFootnoteAtCursor(
            in: textView,
            footnoteText: "Empty",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertNotNil(footnote)
        XCTAssertEqual(footnote?.characterPosition, 0)
        XCTAssertEqual(textView.textStorage.length, 1)
        XCTAssertEqual(textView.selectedRange.location, 1)
    }
    
    // MARK: - Long Text Tests
    
    func testInsertFootnoteWithLongText() throws {
        let longText = String(repeating: "This is a long footnote. ", count: 50)
        let originalText = NSAttributedString(string: "Hello World")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: longText,
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.text, longText)
        XCTAssertEqual(resultString.length, 12)
    }
    
    // MARK: - Multiple Files Tests
    
    func testFootnoteNumberingIndependentAcrossFiles() throws {
        let text = NSAttributedString(string: "Hello")
        
        // Create a second version for testing
        let testVersion2 = Version(content: "Test content 2")
        modelContext.insert(testVersion2)
        
        // Insert in first file
        let (_, fn1) = FootnoteInsertionHelper.insertFootnote(
            in: text,
            at: 2,
            footnoteText: "File 1",
            version: testVersion,
            context: modelContext
        )
        
        // Insert in second file
        let (_, fn2) = FootnoteInsertionHelper.insertFootnote(
            in: text,
            at: 2,
            footnoteText: "File 2",
            version: testVersion2,
            context: modelContext
        )
        
        // Both should be numbered independently
        XCTAssertEqual(fn1.number, 1)
        XCTAssertEqual(fn2.number, 1)
        XCTAssertEqual(fn1.version?.id, testVersion.id)
        XCTAssertEqual(fn2.version?.id, testVersion2.id)
    }
    
    // MARK: - Attributed Text Preservation Tests
    
    func testInsertFootnotePreservesFormatting() throws {
        let mutableText = NSMutableAttributedString(string: "Hello World")
        
        // Add some formatting
        mutableText.addAttribute(
            .font,
            value: UIFont.boldSystemFont(ofSize: 20),
            range: NSRange(location: 0, length: 5)
        )
        mutableText.addAttribute(
            .foregroundColor,
            value: UIColor.red,
            range: NSRange(location: 6, length: 5)
        )
        
        let (resultString, _) = FootnoteInsertionHelper.insertFootnote(
            in: mutableText,
            at: 5,
            footnoteText: "Test",
            version: testVersion,
            context: modelContext
        )
        
        // Check that formatting is preserved
        let boldFont = resultString.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        XCTAssertNotNil(boldFont)
        
        // Red color should still be at position 7 (adjusted for attachment)
        let redColor = resultString.attribute(.foregroundColor, at: 7, effectiveRange: nil) as? UIColor
        XCTAssertNotNil(redColor)
    }
    
    // MARK: - Attachment Verification Tests
    
    func testFootnoteAttachmentHasCorrectID() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 3,
            footnoteText: "Test",
            version: testVersion,
            context: modelContext
        )
        
        let attachment = resultString.attribute(.attachment, at: 3, effectiveRange: nil) as? FootnoteAttachment
        
        XCTAssertNotNil(attachment)
        XCTAssertEqual(attachment?.footnoteID, footnote.attachmentID)
    }
    
    func testFootnoteAttachmentHasCorrectNumber() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        // Create first footnote
        let (after1, fn1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 2,
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        // Create second footnote
        let (after2, fn2) = FootnoteInsertionHelper.insertFootnote(
            in: after1,
            at: 4,
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        let attachment1 = after2.attribute(.attachment, at: 2, effectiveRange: nil) as? FootnoteAttachment
        let attachment2 = after2.attribute(.attachment, at: 4, effectiveRange: nil) as? FootnoteAttachment
        
        XCTAssertEqual(attachment1?.number, fn1.number)
        XCTAssertEqual(attachment2?.number, fn2.number)
    }
    
    // MARK: - Edge Cases
    
    func testInsertFootnoteWithEmptyFootnoteText() throws {
        let originalText = NSAttributedString(string: "Hello")
        
        let (resultString, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 3,
            footnoteText: "",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.text, "")
        XCTAssertEqual(resultString.length, 6)
    }
    
    func testInsertFootnoteWithSpecialCharacters() throws {
        let originalText = NSAttributedString(string: "Hello")
        let specialText = "Test with émojis 😀 and spëcial çharacters"
        
        let (_, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 3,
            footnoteText: specialText,
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.text, specialText)
    }
    
    func testInsertFootnoteWithNewlines() throws {
        let originalText = NSAttributedString(string: "Hello")
        let multilineText = "Line 1\nLine 2\nLine 3"
        
        let (_, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 3,
            footnoteText: multilineText,
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(footnote.text, multilineText)
    }
    
    // MARK: - Remove Footnote Tests
    
    func testRemoveFootnoteFromAttributedString() throws {
        // Create text with a footnote
        let originalText = NSAttributedString(string: "Hello World")
        let (textWithFootnote, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: "Test footnote",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(textWithFootnote.length, 12) // 11 chars + 1 attachment
        
        // Remove the footnote using its attachmentID
        let result = FootnoteInsertionHelper.removeFootnote(
            from: textWithFootnote,
            footnoteID: footnote.attachmentID
        )
        
        // Verify attachment was removed
        XCTAssertEqual(result.length, 11) // Back to original length
        XCTAssertEqual(result.string, "Hello World")
        
        // Verify no attachment remains at position 5
        let attachment = result.attribute(.attachment, at: 5, effectiveRange: nil)
        XCTAssertNil(attachment)
    }
    
    func testRemoveFootnoteFromTextView() throws {
        // Create a UITextView with a footnote
        let textView = UITextView()
        let originalText = NSAttributedString(string: "Hello World")
        textView.attributedText = originalText
        
        // Insert footnote
        let (textWithFootnote, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: "Test footnote",
            version: testVersion,
            context: modelContext
        )
        
        textView.attributedText = textWithFootnote
        XCTAssertEqual(textView.attributedText.length, 12)
        
        // Remove the footnote
        let removedRange = FootnoteInsertionHelper.removeFootnoteFromTextView(
            textView,
            footnoteID: footnote.attachmentID
        )
        
        // Verify removal succeeded
        XCTAssertNotNil(removedRange)
        XCTAssertEqual(removedRange?.location, 5)
        XCTAssertEqual(removedRange?.length, 1)
        
        // Verify text view updated
        XCTAssertEqual(textView.attributedText.length, 11)
        XCTAssertEqual(textView.attributedText.string, "Hello World")
    }
    
    func testRemoveNonexistentFootnote() throws {
        // Create text without footnotes
        let text = NSAttributedString(string: "Hello World")
        
        // Try to remove a footnote that doesn't exist
        let result = FootnoteInsertionHelper.removeFootnote(
            from: text,
            footnoteID: UUID() // Random UUID that won't match anything
        )
        
        // Text should be unchanged
        XCTAssertEqual(result.length, text.length)
        XCTAssertEqual(result.string, text.string)
    }
    
    func testRemoveFootnoteFromTextViewReturnsNilIfNotFound() throws {
        // Create text view without footnotes
        let textView = UITextView()
        textView.attributedText = NSAttributedString(string: "Hello World")
        
        // Try to remove a footnote that doesn't exist
        let removedRange = FootnoteInsertionHelper.removeFootnoteFromTextView(
            textView,
            footnoteID: UUID()
        )
        
        // Should return nil when not found
        XCTAssertNil(removedRange)
        
        // Text should be unchanged
        XCTAssertEqual(textView.attributedText.length, 11)
    }
    
    func testRemoveMiddleFootnote() throws {
        // Create text with three footnotes
        let originalText = NSAttributedString(string: "One Two Three")
        
        let (afterFirst, footnote1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 3, // After "One"
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        let (afterSecond, footnote2) = FootnoteInsertionHelper.insertFootnote(
            in: afterFirst,
            at: 8, // After "Two" (adjusted for first attachment)
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        let (afterThird, footnote3) = FootnoteInsertionHelper.insertFootnote(
            in: afterSecond,
            at: 15, // After "Three" (adjusted for two attachments)
            footnoteText: "Third",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(afterThird.length, 16) // 13 chars + 3 attachments
        
        // Remove the middle footnote
        let result = FootnoteInsertionHelper.removeFootnote(
            from: afterThird,
            footnoteID: footnote2.attachmentID
        )
        
        // Should have removed one attachment
        XCTAssertEqual(result.length, 15) // 13 chars + 2 attachments
        
        // Verify first and third footnotes still exist
        let attachment1 = result.attribute(.attachment, at: 3, effectiveRange: nil) as? FootnoteAttachment
        let attachment3 = result.attribute(.attachment, at: 14, effectiveRange: nil) as? FootnoteAttachment
        
        XCTAssertNotNil(attachment1)
        XCTAssertEqual(attachment1?.footnoteID, footnote1.attachmentID)
        
        XCTAssertNotNil(attachment3)
        XCTAssertEqual(attachment3?.footnoteID, footnote3.attachmentID)
    }
    
    func testRemoveAllFootnotes() throws {
        // Create text with multiple footnotes
        let originalText = NSAttributedString(string: "Hello World")
        
        let (afterFirst, footnote1) = FootnoteInsertionHelper.insertFootnote(
            in: originalText,
            at: 5,
            footnoteText: "First",
            version: testVersion,
            context: modelContext
        )
        
        let (afterSecond, footnote2) = FootnoteInsertionHelper.insertFootnote(
            in: afterFirst,
            at: 11,
            footnoteText: "Second",
            version: testVersion,
            context: modelContext
        )
        
        XCTAssertEqual(afterSecond.length, 13) // 11 chars + 2 attachments
        
        // Remove first footnote
        let afterRemoveFirst = FootnoteInsertionHelper.removeFootnote(
            from: afterSecond,
            footnoteID: footnote1.attachmentID
        )
        
        XCTAssertEqual(afterRemoveFirst.length, 12)
        
        // Remove second footnote
        let final = FootnoteInsertionHelper.removeFootnote(
            from: afterRemoveFirst,
            footnoteID: footnote2.attachmentID
        )
        
        // Should be back to original text
        XCTAssertEqual(final.length, 11)
        XCTAssertEqual(final.string, "Hello World")
        
        // Verify no attachments remain
        var foundAttachment = false
        final.enumerateAttribute(.attachment, in: NSRange(location: 0, length: final.length)) { value, range, stop in
            if value != nil {
                foundAttachment = true
            }
        }
        XCTAssertFalse(foundAttachment)
    }
    
    func testRemoveFootnotePreservesOtherFormatting() throws {
        // Create attributed text with formatting
        let mutableText = NSMutableAttributedString(string: "Hello World")
        mutableText.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 17), range: NSRange(location: 0, length: 5))
        mutableText.addAttribute(.foregroundColor, value: UIColor.red, range: NSRange(location: 6, length: 5))
        
        // Insert footnote
        let (textWithFootnote, footnote) = FootnoteInsertionHelper.insertFootnote(
            in: mutableText,
            at: 5,
            footnoteText: "Test",
            version: testVersion,
            context: modelContext
        )
        
        // Remove footnote
        let result = FootnoteInsertionHelper.removeFootnote(
            from: textWithFootnote,
            footnoteID: footnote.attachmentID
        )
        
        // Verify formatting preserved
        let boldFont = result.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        XCTAssertTrue(boldFont?.fontDescriptor.symbolicTraits.contains(.traitBold) ?? false)
        
        let redColor = result.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? UIColor
        XCTAssertEqual(redColor, UIColor.red)
    }
}

