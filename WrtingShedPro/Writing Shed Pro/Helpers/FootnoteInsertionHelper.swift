//
//  FootnoteInsertionHelper.swift
//  Writing Shed Pro
//
//  Feature 015: Footnotes
//  Created by GitHub Copilot on 21/11/2025.
//

import Foundation
import UIKit
import SwiftData

/// Helper methods for inserting and managing footnote attachments in attributed text
struct FootnoteInsertionHelper {

    /// Reconstruct only unambiguous markers already present as placeholder characters.
    static func restoringMissingMarkers(
        in content: NSAttributedString,
        footnotes: [FootnoteModel],
        markerStyle: FootnoteMarkerStyle
    ) -> NSAttributedString? {
        let text = content.string as NSString
        let existingIDs = Set(content.footnoteAttachments().map { $0.0.footnoteID })
        let byPosition = Dictionary(grouping: footnotes, by: \.characterPosition)
        let byID = Dictionary(grouping: footnotes, by: \.attachmentID)
        let result = NSMutableAttributedString(attributedString: content)
        var restored = false

        for position in 0..<text.length where text.character(at: position) == 0xFFFC {
            if content.attribute(.attachment, at: position, effectiveRange: nil) != nil ||
                content.attribute(.referenceType, at: position, effectiveRange: nil) != nil ||
                content.attribute(.referenceID, at: position, effectiveRange: nil) != nil {
                continue
            }
            guard let matches = byPosition[position], matches.count == 1,
                  let footnote = matches.first,
                  byID[footnote.attachmentID]?.count == 1,
                  !existingIDs.contains(footnote.attachmentID) else {
                return nil
            }
            let attachment = FootnoteAttachment(footnoteID: footnote.attachmentID, number: footnote.number)
            attachment.markerStyle = markerStyle
            result.addAttribute(.attachment, value: attachment, range: NSRange(location: position, length: 1))
            restored = true
        }
        return restored ? result : nil
    }
    
    // MARK: - Insertion
    
    /// Insert a footnote attachment at the specified position
    /// - Parameters:
    ///   - attributedText: The attributed string to modify
    ///   - position: Character position where to insert the footnote
    ///   - footnoteText: The footnote text content
    ///   - version: The version to attach the footnote to
    ///   - context: SwiftData model context
    /// - Returns: Tuple of (updated attributed string, created FootnoteModel)
    @MainActor
    static func insertFootnote(
        in attributedText: NSAttributedString,
        at position: Int,
        footnoteText: String,
        version: Version,
        context: ModelContext,
        markerStyle: FootnoteMarkerStyle = .numeric
    ) -> (NSAttributedString, FootnoteModel) {
        let effectiveContext = version.modelContext ?? context
        let mutableText = NSMutableAttributedString(attributedString: attributedText)
        
        // Create the footnote attachment with a placeholder number;
        // the authoritative number comes from createFootnote after renumbering.
        let attachmentID = UUID()
        let attachment = FootnoteAttachment(footnoteID: attachmentID, number: 1)
        attachment.markerStyle = markerStyle
        
        // Create attributed string with the attachment
        let attachmentString = NSAttributedString(attachment: attachment)
        
        // Insert at the specified position
        let safePosition = min(max(0, position), mutableText.length)
        mutableText.insert(attachmentString, at: safePosition)

        // Create the footnote model in the database (calculates and renumbers)
        let footnote = FootnoteManager.shared.createFootnote(
            version: version,
            characterPosition: safePosition,
            attachmentID: attachmentID,
            text: footnoteText,
            context: effectiveContext
        )

        syncFootnotesWithMarkers(
            in: mutableText,
            forVersion: version,
            context: effectiveContext,
            markerStyle: markerStyle,
            deleteMissingModels: false
        )
        
        return (mutableText, footnote)
    }
    
    /// Insert a footnote at the current cursor position in a UITextView
    /// - Parameters:
    ///   - textView: The text view
    ///   - footnoteText: The footnote text content
    ///   - version: The version to attach the footnote to
    ///   - context: SwiftData model context
    /// - Returns: The created FootnoteModel
    @MainActor
    @discardableResult
    static func insertFootnoteAtCursor(
        in textView: UITextView,
        footnoteText: String,
        version: Version,
        context: ModelContext,
        markerStyle: FootnoteMarkerStyle = .numeric
    ) -> FootnoteModel? {
        let effectiveContext = version.modelContext ?? context
        let textStorage = textView.textStorage
        
        let insertPosition = textView.selectedRange.location
        
        // Create the footnote attachment with a placeholder number;
        // the authoritative number comes from createFootnote after renumbering.
        let attachmentID = UUID()
        let attachment = FootnoteAttachment(footnoteID: attachmentID, number: 1)
        attachment.markerStyle = markerStyle
        
        // Create attributed string with the attachment
        let attachmentString = NSAttributedString(attachment: attachment)
        
        // Insert at cursor
        textStorage.insert(attachmentString, at: insertPosition)
        
        // Place cursor after the footnote marker
        textView.selectedRange = NSRange(location: insertPosition + 1, length: 0)

        // Create the footnote model in the database (calculates and renumbers)
        let footnote = FootnoteManager.shared.createFootnote(
            version: version,
            characterPosition: insertPosition,
            attachmentID: attachmentID,
            text: footnoteText,
            context: effectiveContext
        )

        syncFootnotesWithMarkers(
            in: textStorage,
            forVersion: version,
            context: effectiveContext,
            markerStyle: markerStyle,
            deleteMissingModels: false
        )
        
        return footnote
    }

    /// Make the visible marker order in attributed text authoritative for footnote
    /// positions and numbers, then replace marker attachments to match those numbers.
    @MainActor
    @discardableResult
    static func syncFootnotesWithMarkers(
        in attributedText: NSMutableAttributedString,
        forVersion version: Version,
        context: ModelContext,
        markerStyle: FootnoteMarkerStyle = .numeric,
        deleteMissingModels: Bool = true
    ) -> Bool {
        let effectiveContext = version.modelContext ?? context
        var markers: [(attachment: FootnoteAttachment, range: NSRange)] = []
        attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributedText.length), options: []) { value, range, _ in
            if let attachment = value as? FootnoteAttachment {
                markers.append((attachment, range))
            }
        }

        #if DEBUG
        let markerSummary = markers
            .sorted { $0.range.location < $1.range.location }
            .map { "@\($0.range.location)#\($0.attachment.number):\($0.attachment.footnoteID.uuidString.prefix(8))" }
            .joined(separator: ",")
        print("🧪 [FootnoteDiag] syncFootnotesWithMarkers BEGIN len=\(attributedText.length) markers=[\(markerSummary)] deleteMissing=\(deleteMissingModels)")
        #endif

        let markersByID = Dictionary(grouping: markers, by: { $0.attachment.footnoteID })
        let activeFootnotes = FootnoteManager.shared.getActiveFootnotes(forVersion: version, context: effectiveContext)
        var footnotesByAttachmentID: [UUID: FootnoteModel] = [:]
        for footnote in activeFootnotes where footnotesByAttachmentID[footnote.attachmentID] == nil {
            footnotesByAttachmentID[footnote.attachmentID] = footnote
        }
        var changed = false

        if deleteMissingModels {
            for footnote in activeFootnotes where markersByID[footnote.attachmentID] == nil {
                FootnoteManager.shared.deleteFootnote(footnote, context: effectiveContext)
                footnotesByAttachmentID[footnote.attachmentID] = nil
                changed = true
            }
        }

        var seenAttachmentIDs = Set<UUID>()
        let orderedMarkers = markers
            .sorted { $0.range.location < $1.range.location }
            .filter { seenAttachmentIDs.insert($0.attachment.footnoteID).inserted }

        for (index, marker) in orderedMarkers.enumerated() {
            guard let footnote = footnotesByAttachmentID[marker.attachment.footnoteID] else { continue }
            let expectedNumber = index + 1
            let expectedPosition = marker.range.location

            if footnote.number != expectedNumber {
                footnote.updateNumber(expectedNumber)
                changed = true
            }
            if footnote.characterPosition != expectedPosition {
                footnote.updatePosition(expectedPosition)
                changed = true
            }
            if marker.attachment.number != expectedNumber || marker.attachment.markerStyle != markerStyle {
                let replacement = FootnoteAttachment(footnoteID: marker.attachment.footnoteID, number: expectedNumber)
                replacement.markerStyle = markerStyle
                attributedText.replaceCharacters(in: marker.range, with: NSAttributedString(attachment: replacement))
                changed = true
            }
        }

        if changed {
            WriteCoalescer.shared?.requestSave()
        }

        #if DEBUG
        let finalSummary = orderedMarkers
            .map { marker -> String in
                let footnote = footnotesByAttachmentID[marker.attachment.footnoteID]
                return "@\(marker.range.location):\(marker.attachment.footnoteID.uuidString.prefix(8))->model#\(footnote?.number ?? -1)pos\(footnote?.characterPosition ?? -1)"
            }
            .joined(separator: ",")
        print("🧪 [FootnoteDiag] syncFootnotesWithMarkers END changed=\(changed) [\(finalSummary)]")
        #endif

        return changed
    }
    // MARK: - Updating
    
    /// Update a footnote attachment's number
    /// - Parameters:
    ///   - attributedText: The attributed string containing the footnote
    ///   - footnoteID: ID of the footnote to update
    ///   - newNumber: New footnote number
    /// - Returns: Updated attributed string
    static func updateFootnoteNumber(
        in attributedText: NSAttributedString,
        footnoteID: UUID,
        newNumber: Int
    ) -> NSAttributedString {
        let mutableText = NSMutableAttributedString(attributedString: attributedText)
        
        // Find the footnote attachment
        if let (attachment, range) = attributedText.footnoteAttachment(withID: footnoteID) {
            let replacement = FootnoteAttachment(footnoteID: attachment.footnoteID, number: newNumber)
            replacement.markerStyle = attachment.markerStyle
            let newAttachmentString = NSAttributedString(attachment: replacement)
            
            // Replace the old attachment
            mutableText.replaceCharacters(in: range, with: newAttachmentString)
            
            #if DEBUG
            print("📝🔄 Updated footnote \(footnoteID) to number \(newNumber)")
            #endif
        }
        
        return mutableText
    }
    
    /// Update all footnote numbers in attributed text based on database state
    /// - Parameters:
    ///   - attributedText: The attributed string
    ///   - version: The version to update footnote numbers for
    ///   - context: SwiftData model context
    /// - Returns: Updated attributed string
    @MainActor
    static func updateAllFootnoteNumbers(
        in attributedText: NSAttributedString,
        forVersion version: Version,
        context: ModelContext,
        markerStyle: FootnoteMarkerStyle = .numeric
    ) -> NSAttributedString {
        let mutableText = NSMutableAttributedString(attributedString: attributedText)
        
        // Get all footnotes from database
        let footnotes = FootnoteManager.shared.getActiveFootnotes(forVersion: version, context: context)
        
        // Update each footnote attachment
        for footnote in footnotes {
            if let (attachment, range) = mutableText.footnoteAttachment(withID: footnote.attachmentID) {
                var needsReplace = false
                if attachment.number != footnote.number {
                    needsReplace = true
                }
                if attachment.markerStyle != markerStyle {
                    needsReplace = true
                }
                
                if needsReplace {
                    let replacement = FootnoteAttachment(footnoteID: attachment.footnoteID, number: footnote.number)
                    replacement.markerStyle = markerStyle
                    let newAttachmentString = NSAttributedString(attachment: replacement)
                    
                    // Replace the old attachment
                    mutableText.replaceCharacters(in: range, with: newAttachmentString)
                    
                    #if DEBUG
                    print("📝🔄 Updated footnote \(footnote.id) to number \(footnote.number) (\(markerStyle.rawValue)) at position \(range.location)")
                    #endif
                }
            }
        }
        
        return mutableText
    }
    
    // MARK: - Removal
    
    /// Remove a footnote attachment from attributed text
    /// - Parameters:
    ///   - attributedText: The attributed string containing the footnote
    ///   - footnoteID: ID of the footnote to remove
    /// - Returns: Updated attributed string
    static func removeFootnote(
        from attributedText: NSAttributedString,
        footnoteID: UUID
    ) -> NSAttributedString {
        let mutableText = NSMutableAttributedString(attributedString: attributedText)
        
        // Find the footnote attachment
        if let (_, range) = attributedText.footnoteAttachment(withID: footnoteID) {
            // Remove the attachment
            mutableText.deleteCharacters(in: range)
            
            #if DEBUG
            print("📝🗑️ Removed footnote \(footnoteID) from text")
            #endif
        }
        
        return mutableText
    }
    
    /// Remove a footnote attachment from a UITextView
    /// - Parameters:
    ///   - textView: The text view
    ///   - footnoteID: ID of the footnote to remove
    /// - Returns: The range where the footnote was removed (for cursor positioning)
    static func removeFootnoteFromTextView(
        _ textView: UITextView,
        footnoteID: UUID
    ) -> NSRange? {
        let textStorage = textView.textStorage
        
        // Debug: Log all footnote attachments in the text
        let allFootnotes = textStorage.footnoteAttachments()
        #if DEBUG
        print("📝🔍 Searching for footnote with attachmentID: \(footnoteID)")
        #endif
        #if DEBUG
        print("📝🔍 Found \(allFootnotes.count) footnote attachments in text:")
        #endif
        for (attachment, range) in allFootnotes {
            #if DEBUG
            print("   - Attachment at position \(range.location), footnoteID: \(attachment.footnoteID), number: \(attachment.number)")
            #endif
        }
        
        // Find the footnote attachment
        if let (_, range) = textStorage.footnoteAttachment(withID: footnoteID) {
            // Delete the attachment
            textStorage.deleteCharacters(in: range)
            
            #if DEBUG
            print("📝🗑️ Removed footnote \(footnoteID) from text view at position \(range.location)")
            #endif
            
            return range
        }
        
        #if DEBUG
        print("⚠️ Footnote attachment with ID \(footnoteID) not found in text")
        #endif
        return nil
    }
    
    // MARK: - Query
    
    /// Find the footnote attachment at a specific position
    /// - Parameters:
    ///   - attributedText: The attributed string to search
    ///   - position: Character position to check
    /// - Returns: The footnote attachment and its ID if found
    static func footnoteAttachment(
        in attributedText: NSAttributedString,
        at position: Int
    ) -> (FootnoteAttachment, UUID)? {
        guard position >= 0 && position < attributedText.length else {
            return nil
        }
        
        let attributes = attributedText.attributes(at: position, effectiveRange: nil)
        
        if let attachment = attributes[.attachment] as? FootnoteAttachment {
            return (attachment, attachment.footnoteID)
        }
        
        return nil
    }
    
    /// Get all footnote positions in the attributed text
    /// - Parameter attributedText: The attributed string
    /// - Returns: Array of (footnote ID, position) tuples
    static func getAllFootnotePositions(
        in attributedText: NSAttributedString
    ) -> [(UUID, Int)] {
        let attachments = attributedText.footnoteAttachments()
        return attachments.map { (attachment, range) in
            (attachment.footnoteID, range.location)
        }
    }
}
