//
//  StyleSheetService.swift
//  Writing Shed Pro
//
//  Service for managing stylesheets and initializing default styles
//

import Foundation
import SwiftData
import UIKit

struct StyleSheetService {

    private static func bulletAdornment(for symbol: String) -> NumberingAdornment {
        switch symbol {
        case "◦": return .plain
        case "▪": return .parentheses
        case "▫": return .rightParen
        case "▸": return .dashBefore
        default: return .period
        }
    }

    private static func defaultBulletAdornment(forStyleName styleName: String) -> NumberingAdornment {
        if styleName.contains("level-3") { return .parentheses }
        if styleName.contains("level-2") { return .plain }
        return .period
    }

    private static let requiredListStyles: [(name: String, displayName: String, numberFormat: NumberFormat, order: Int, level: Int, parentStyleName: String?)] = [
        ("list-numbered", "Numbered List", .decimal, 11, 0, nil),
        ("list-numbered-level-2", "Numbered List Level 2", .lowercaseLetter, 12, 1, "list-numbered"),
        ("list-numbered-level-3", "Numbered List Level 3", .lowercaseRoman, 13, 2, "list-numbered-level-2"),
        ("list-bullet", "Bullet List", .bulletSymbols, 14, 0, nil),
        ("list-bullet-level-2", "Bullet List Level 2", .bulletSymbols, 15, 1, "list-bullet"),
        ("list-bullet-level-3", "Bullet List Level 3", .bulletSymbols, 16, 2, "list-bullet-level-2")
    ]

    static func uniqueStyleSheets(from sheets: [StyleSheet], preferredSheetID: UUID? = nil) -> [StyleSheet] {
        var grouped: [String: [StyleSheet]] = [:]

        for sheet in sheets {
            let normalizedName = sheet.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            grouped[normalizedName, default: []].append(sheet)
        }

        return grouped.values.compactMap { group in
            if group.count == 1 {
                return group.first
            }

            if let preferredSheetID,
               let preferred = group.first(where: { $0.id == preferredSheetID }) {
                return preferred
            }

            return group.sorted { lhs, rhs in
                if lhs.isSystemStyleSheet != rhs.isSystemStyleSheet {
                    return lhs.isSystemStyleSheet
                }
                return lhs.createdDate <= rhs.createdDate
            }.first
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func canonicalSystemStyleSheet(from sheets: [StyleSheet]) -> StyleSheet? {
        sheets.sorted { lhs, rhs in
            let lhsStyleCount = lhs.textStyles?.count ?? 0
            let rhsStyleCount = rhs.textStyles?.count ?? 0
            if lhsStyleCount != rhsStyleCount {
                return lhsStyleCount > rhsStyleCount
            }

            let lhsHeadingCount = lhs.textStyles?.filter { $0.styleCategory == .heading }.count ?? 0
            let rhsHeadingCount = rhs.textStyles?.filter { $0.styleCategory == .heading }.count ?? 0
            if lhsHeadingCount != rhsHeadingCount {
                return lhsHeadingCount > rhsHeadingCount
            }

            let lhsProjects = lhs.projects?.count ?? 0
            let rhsProjects = rhs.projects?.count ?? 0
            if lhsProjects != rhsProjects {
                return lhsProjects > rhsProjects
            }
            return lhs.createdDate <= rhs.createdDate
        }.first
    }
    
    // MARK: - Default StyleSheet Creation

    static func duplicateStyleSheet(_ original: StyleSheet, name: String? = nil) -> StyleSheet {
        let duplicate = StyleSheet(
            name: name ?? "\(original.name) Copy",
            isSystemStyleSheet: false
        )
        duplicate.footnoteMarkerStyleRaw = original.footnoteMarkerStyleRaw
        let shouldNormalizeDefaultBodySizes = original.isSystemStyleSheet

        let copiedTextStyles = (original.textStyles ?? []).map { style in
            let copy = TextStyleModel(
                name: style.name,
                displayName: style.displayName,
                displayOrder: style.displayOrder
            )
            copy.fontSize = style.fontSize
            copy.fontFamily = style.fontFamily
            copy.fontName = style.fontName
            copy.isBold = style.isBold
            copy.isItalic = style.isItalic
            copy.isUnderlined = style.isUnderlined
            copy.isStrikethrough = style.isStrikethrough
            copy.textColor = style.textColor
            copy.alignment = style.alignment
            copy.lineSpacing = style.lineSpacing
            copy.paragraphSpacingBefore = style.paragraphSpacingBefore
            copy.paragraphSpacingAfter = style.paragraphSpacingAfter
            copy.firstLineIndent = style.firstLineIndent
            copy.headIndent = style.headIndent
            copy.tailIndent = style.tailIndent
            copy.lineHeightMultiple = style.lineHeightMultiple
            copy.minimumLineHeight = style.minimumLineHeight
            copy.maximumLineHeight = style.maximumLineHeight
            copy.numberFormat = style.numberFormat
            copy.numberAdornment = style.numberAdornment
            copy.styleCategory = style.styleCategory
            copy.isSystemStyle = style.isSystemStyle
            copy.parentStyleName = style.parentStyleName
            copy.followOnStyleName = style.followOnStyleName
            copy.includeInTOC = style.includeInTOC
            copy.tocLevel = style.tocLevel
            copy.isFirstParagraphStyle = style.isFirstParagraphStyle

            if shouldNormalizeDefaultBodySizes {
                let normalizedDisplayName = copy.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                switch copy.name {
                case UIFont.TextStyle.body.rawValue:
                    copy.fontSize = 12
                case UIFont.TextStyle.callout.rawValue:
                    copy.fontSize = 11
                case UIFont.TextStyle.subheadline.rawValue, "UICTFontTextStyleSubheadline":
                    copy.fontSize = 10
                default:
                    switch normalizedDisplayName {
                    case "Body": copy.fontSize = 12
                    case "Body 1": copy.fontSize = 11
                    case "Body 2": copy.fontSize = 10
                    default: break
                    }
                }
            }

            copy.styleSheet = duplicate
            return copy
        }

        let copiedImageStyles = (original.imageStyles ?? []).map { style in
            let copy = ImageStyle(
                name: style.name,
                displayName: style.displayName,
                displayOrder: style.displayOrder,
                defaultScale: style.defaultScale,
                defaultAlignment: style.defaultAlignment,
                hasCaptionByDefault: style.hasCaptionByDefault,
                defaultCaptionStyle: style.defaultCaptionStyle,
                defaultSpacingAbove: style.defaultSpacingAbove,
                defaultSpacingBelow: style.defaultSpacingBelow,
                defaultBorderStyle: style.defaultBorderStyle,
                defaultBorderPadding: style.defaultBorderPadding,
                isSystemStyle: style.isSystemStyle
            )
            copy.styleSheet = duplicate
            return copy
        }

        duplicate.textStyles = copiedTextStyles
        duplicate.imageStyles = copiedImageStyles
        return duplicate
    }
    
    /// Create the default system stylesheet with all UIFont.TextStyle equivalents
    static func createDefaultStyleSheet() -> StyleSheet {
        let sheet = StyleSheet(name: "Default", isSystemStyleSheet: true)
        
        // System text styles based on UIFont.TextStyle
        // Format: (textStyle, displayName, category, order, customFontSize, includeInTOC, tocLevel)
        let systemStyles: [(UIFont.TextStyle, String, StyleCategory, Int, CGFloat?, Bool, Int)] = [
            (.largeTitle, "Large Title", .heading, 0, nil, true, 0),   // TOC Level 0 (no indent)
            (.title1, "Title 1", .heading, 1, nil, true, 0),           // TOC Level 0 (no indent)
            (.title2, "Title 2", .heading, 2, nil, true, 1),           // TOC Level 1 (first indent)
            (.title3, "Title 3", .heading, 3, nil, true, 2),           // TOC Level 2 (second indent)
            (.headline, "Headline", .heading, 4, nil, true, 3),        // TOC Level 3 (third indent)
            (.body, "Body", .text, 5, 12, false, 0),
            (.callout, "Body 1", .text, 6, 11, false, 0),  // Renamed to Body 1, set to 11pt
            (.subheadline, "Body 2", .text, 7, 10, false, 0),  // Renamed to Body 2, set to 10pt
            (.footnote, "Footnote", .footnote, 8, nil, false, 0),  // Keep for pagination but hidden from picker
            (.caption1, "Caption 1", .text, 9, nil, false, 0),
            (.caption2, "Caption 2", .text, 10, nil, false, 0)
        ]
        
        var styles: [TextStyleModel] = []
        
        for (textStyle, displayName, category, order, customFontSize, includeInTOC, tocLevel) in systemStyles {
            let font = UIFont.preferredFont(forTextStyle: textStyle)
            
            // Set bold/italic explicitly based on style type
            // All heading-category styles should be bold (Large Title, Title 1–3, Headline)
            let isBold = (category == .heading)
            let isItalic = false
            
            // Use custom font size if provided, otherwise use system default
            // Platform scaling (Mac Catalyst) now applied at render time in generateFont()
            let fontSize = customFontSize ?? font.pointSize
            
            // Footnote styles always have numbering with decimal format and plain adornment
            let numberFormat: NumberFormat = (category == .footnote) ? .decimal : .none
            let numberAdornment: NumberingAdornment = (category == .footnote) ? .plain : .period
            
            let style = TextStyleModel(
                name: textStyle.rawValue,
                displayName: displayName,
                displayOrder: order,
                fontSize: fontSize,
                isBold: isBold,
                isItalic: isItalic,
                alignment: .left,  // Explicitly set left alignment for system styles
                numberFormat: numberFormat,
                styleCategory: category,
                isSystemStyle: true
            )
            
            // Set adornment after initialization
            style.numberAdornment = numberAdornment
            
            // Set TOC properties for heading styles
            style.includeInTOC = includeInTOC
            style.tocLevel = tocLevel

            // Default first paragraph style for brand-new documents.
            if textStyle == .body {
                style.isFirstParagraphStyle = true
            }
            
            styles.append(style)
        }
        
        // Add specialized list styles
        // Base indentation per level: 36 points (0.5 inches)
        let listIndentPerLevel: CGFloat = 36.0
        
        // List styles: (name, displayName, numberFormat, order, level, bulletChar, parentStyleName)
        // Level 0 = base, Level 1 = first sub-level, Level 2 = second sub-level
        // parentStyleName is used to reset sub-list numbering when parent changes
        let listStyles: [(String, String, NumberFormat, Int, Int, String?, String?)] = [
            // Numbered lists
            ("list-numbered", "Numbered List", .decimal, 11, 0, nil, nil),
            ("list-numbered-level-2", "Numbered List Level 2", .lowercaseLetter, 12, 1, nil, "list-numbered"),
            ("list-numbered-level-3", "Numbered List Level 3", .lowercaseRoman, 13, 2, nil, "list-numbered-level-2"),
            // Bullet lists
            ("list-bullet", "Bullet List", .bulletSymbols, 14, 0, "•", nil),
            ("list-bullet-level-2", "Bullet List Level 2", .bulletSymbols, 15, 1, "◦", "list-bullet"),
            ("list-bullet-level-3", "Bullet List Level 3", .bulletSymbols, 16, 2, "▪", "list-bullet-level-2")
        ]
        
        for (name, displayName, numberFormat, order, level, bulletChar, parentStyle) in listStyles {
            let headIndent = listIndentPerLevel * CGFloat(level + 1)
            let style = TextStyleModel(
                name: name,
                displayName: displayName,
                displayOrder: order,
                fontSize: 12,
                alignment: .left,  // Explicitly set left alignment for list styles
                headIndent: headIndent,
                numberFormat: numberFormat,
                styleCategory: .list,
                isSystemStyle: false
            )
            style.parentStyleName = parentStyle
            if numberFormat == .bulletSymbols, let bulletChar {
                style.numberAdornment = bulletAdornment(for: bulletChar)
            } else {
                style.numberAdornment = .period
            }
            styles.append(style)
        }
        
        sheet.textStyles = styles
        
        // Set relationships for text styles
        for style in styles {
            style.styleSheet = sheet
        }
        
        // Add default image style
        let defaultImageStyle = ImageStyle.createDefault()
        defaultImageStyle.styleSheet = sheet
        sheet.imageStyles = [defaultImageStyle]
        
        return sheet
    }

    @discardableResult
    static func ensureDefaultImageStyle(in styleSheet: StyleSheet, context: ModelContext) -> ImageStyle {
        if let existingStyle = styleSheet.imageStyles?.first {
            return existingStyle
        }

        let persistedStyles = (try? context.fetch(FetchDescriptor<ImageStyle>())) ?? []
        if let linkedStyle = persistedStyles.first(where: { $0.styleSheet?.id == styleSheet.id }) {
            styleSheet.imageStyles = [linkedStyle]
            return linkedStyle
        }

        let defaultImageStyle = ImageStyle.createDefault()
        defaultImageStyle.isSystemStyle = styleSheet.isSystemStyleSheet
        defaultImageStyle.styleSheet = styleSheet
        styleSheet.imageStyles = [defaultImageStyle]
        styleSheet.modifiedDate = Date()
        context.insert(defaultImageStyle)
        Task { @MainActor in
            WriteCoalescer.shared?.requestSave(reason: "ensure-default-image-style")
        }
        return defaultImageStyle
    }
    
    // MARK: - Style Category Migration
    
    /// Fix categories for existing system styles that were created before categories were properly set
    static func fixStyleCategories(in stylesheet: StyleSheet, context: ModelContext) {
        guard let styles = stylesheet.textStyles else {
            #if DEBUG
            print("⚠️ No styles found in stylesheet")
            #endif
            return
        }
        
        #if DEBUG
        print("🔧 Checking \(styles.count) styles for category fixes...")
        #endif
        
        // Map of style names to their correct categories.
        // Build from pairs so legacy aliases that equal modern raw values do not crash with duplicate keys.
        let categoryPairs: [(String, StyleCategory)] = [
            (UIFont.TextStyle.largeTitle.rawValue, .heading),   // Large Title
            ("UICTFontTextStyleTitle0", .heading),             // Legacy alias for Large Title
            (UIFont.TextStyle.title1.rawValue, .heading),        // Title 1
            (UIFont.TextStyle.title2.rawValue, .heading),        // Title 2
            (UIFont.TextStyle.title3.rawValue, .heading),        // Title 3
            (UIFont.TextStyle.headline.rawValue, .heading),      // Headline
            (UIFont.TextStyle.body.rawValue, .text),             // Body
            (UIFont.TextStyle.callout.rawValue, .text),          // Body 1
            (UIFont.TextStyle.subheadline.rawValue, .text),      // Body 2 (usually UICTFontTextStyleSubhead)
            ("UICTFontTextStyleSubheadline", .text),           // Legacy alias for Body 2
            (UIFont.TextStyle.footnote.rawValue, .footnote),     // Footnote
            (UIFont.TextStyle.caption1.rawValue, .text),         // Caption 1
            (UIFont.TextStyle.caption2.rawValue, .text),         // Caption 2
            ("list-numbered", .list),                          // Numbered List
            ("list-numbered-level-2", .list),                  // Numbered List Level 2
            ("list-numbered-level-3", .list),                  // Numbered List Level 3
            ("list-bullet", .list),                            // Bullet List
            ("list-bullet-level-2", .list),                    // Bullet List Level 2
            ("list-bullet-level-3", .list)                     // Bullet List Level 3
        ]
        var categoryMap: [String: StyleCategory] = [:]
        for (name, category) in categoryPairs {
            if categoryMap[name] == nil {
                categoryMap[name] = category
            }
        }
        
        // Obsolete styles to remove
        let obsoleteStyleNames = ["list-lowercase-letter", "list-uppercase-letter"]
        
        var fixedCount = 0
        var deletedCount = 0
        
        for style in styles {
            // Check if this is an obsolete style that should be deleted
            if obsoleteStyleNames.contains(style.name) {
                #if DEBUG
                print("🗑️ Removing obsolete style: \(style.displayName)")
                #endif
                context.delete(style)
                deletedCount += 1
                continue
            }
            
            // Fix category if needed
            if let correctCategory = categoryMap[style.name] {
                if style.styleCategory != correctCategory {
                    #if DEBUG
                    print("📝 Fixing category for \(style.displayName): \(style.styleCategory.rawValue) -> \(correctCategory.rawValue)")
                    #endif
                    style.styleCategory = correctCategory
                    fixedCount += 1
                    
                    // Also fix numbering for footnotes
                    if correctCategory == .footnote {
                        style.numberFormat = .decimal
                        style.numberAdornment = .plain
                        #if DEBUG
                        print("   Also set footnote numbering to decimal/plain")
                        #endif
                    }
                }
            }
        }
        
        if fixedCount > 0 || deletedCount > 0 {
            #if DEBUG
            print("✅ Fixed \(fixedCount) style categories, deleted \(deletedCount) obsolete styles - saving...")
            #endif
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        } else {
            #if DEBUG
            print("✅ All style categories are correct, no obsolete styles found")
            #endif
        }
    }

    // MARK: - List Style Repair

    /// Ensures all required built-in list styles exist and have minimally valid list metadata.
    /// Returns number of created or repaired styles for this stylesheet.
    @discardableResult
    static func repairRequiredListStyles(in stylesheet: StyleSheet, context: ModelContext) -> Int {
        if stylesheet.textStyles == nil {
            stylesheet.textStyles = []
        }

        let indentPerLevel: CGFloat = 36.0
        var repairCount = 0

        for template in requiredListStyles {
            if let existing = stylesheet.textStyles?.first(where: { $0.name == template.name }) {
                var didRepair = false

                if existing.styleCategory != .list {
                    existing.styleCategory = .list
                    didRepair = true
                }

                if existing.numberFormat == .none {
                    existing.numberFormat = template.numberFormat
                    didRepair = true
                }

                if template.numberFormat == .bulletSymbols {
                    let expectedAdornment = defaultBulletAdornment(forStyleName: template.name)
                    if existing.numberAdornment != expectedAdornment {
                        existing.numberAdornment = expectedAdornment
                        didRepair = true
                    }
                }

                let targetHeadIndent = indentPerLevel * CGFloat(template.level + 1)
                if existing.headIndent <= 0 {
                    existing.headIndent = targetHeadIndent
                    didRepair = true
                }

                if existing.firstLineIndent <= 0 {
                    existing.firstLineIndent = targetHeadIndent
                    didRepair = true
                }

                if existing.parentStyleName != template.parentStyleName {
                    existing.parentStyleName = template.parentStyleName
                    didRepair = true
                }

                if existing.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    existing.displayName = template.displayName
                    didRepair = true
                }

                if didRepair {
                    repairCount += 1
                }
                continue
            }

            let headIndent = indentPerLevel * CGFloat(template.level + 1)
            let style = TextStyleModel(
                name: template.name,
                displayName: template.displayName,
                displayOrder: template.order,
                fontSize: 12,
                alignment: .left,
                firstLineIndent: headIndent,
                headIndent: headIndent,
                numberFormat: template.numberFormat,
                styleCategory: .list,
                isSystemStyle: false
            )
            style.parentStyleName = template.parentStyleName
            if template.numberFormat == .bulletSymbols {
                style.numberAdornment = defaultBulletAdornment(forStyleName: template.name)
            } else {
                style.numberAdornment = .period
            }
            style.styleSheet = stylesheet
            stylesheet.textStyles?.append(style)
            context.insert(style)
            repairCount += 1
        }

        if repairCount > 0 {
            stylesheet.modifiedDate = Date()
        }

        return repairCount
    }

    /// Runs required list style repair across all stylesheets.
    /// Returns (updatedSheetCount, repairedStyleCount).
    @discardableResult
    static func repairRequiredListStyles(context: ModelContext) -> (Int, Int) {
        let descriptor = FetchDescriptor<StyleSheet>()
        guard let sheets = try? context.fetch(descriptor) else {
            return (0, 0)
        }

        var updatedSheetCount = 0
        var repairedStyleCount = 0

        for sheet in sheets {
            let repaired = repairRequiredListStyles(in: sheet, context: context)
            if repaired > 0 {
                updatedSheetCount += 1
                repairedStyleCount += repaired
            }
        }

        if repairedStyleCount > 0 {
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        }

        return (updatedSheetCount, repairedStyleCount)
    }

    // MARK: - One-Time Legacy Font Normalization

    /// Normalizes document font sizes that were inflated by the legacy iPhone save scaling path.
    /// Returns (normalizedFileCount, scannedFileCount).
    @discardableResult
    static func normalizeLegacyIPhoneScaledFonts(context: ModelContext) -> (Int, Int) {
        let descriptor = FetchDescriptor<TextFile>()
        guard let files = try? context.fetch(descriptor) else {
            return (0, 0)
        }

        let legacyScaleInverse: CGFloat = 1.0 / 0.55
        let normalizeScale: CGFloat = 0.55

        var normalizedCount = 0

        for file in files {
            guard let version = file.currentVersion,
                  let content = version.attributedContent,
                  content.length > 0 else {
                continue
            }

            if needsLegacyIPhoneNormalization(content: content, file: file, inverseScale: legacyScaleInverse) {
                let normalized = AttributedStringSerializer.scaleFonts(content, scaleFactor: normalizeScale)
                version.attributedContent = normalized
                file.modifiedDate = Date()
                normalizedCount += 1
            }
        }

        if normalizedCount > 0 {
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        }

        return (normalizedCount, files.count)
    }

    /// Detects likely legacy iPhone-scaled content by comparing paragraph run fonts
    /// against expected style font sizes multiplied by the legacy inverse scale.
    private static func needsLegacyIPhoneNormalization(
        content: NSAttributedString,
        file: TextFile,
        inverseScale: CGFloat
    ) -> Bool {
        guard let styleSheet = file.project?.styleSheet else {
            return false
        }

        var checkedRuns = 0
        var inflatedMatches = 0

        content.enumerateAttributes(in: NSRange(location: 0, length: content.length), options: []) { attrs, _, _ in
            guard let runFont = attrs[.font] as? UIFont,
                  let styleName = attrs[.textStyle] as? String,
                  let style = styleSheet.style(named: styleName) else {
                return
            }

            checkedRuns += 1

            let expectedSize = style.generateFont(applyPlatformScaling: true).pointSize
            let inflatedExpected = expectedSize * inverseScale
            if abs(runFont.pointSize - inflatedExpected) <= 0.8 {
                inflatedMatches += 1
            }
        }

        guard checkedRuns >= 3 else {
            return false
        }

        // Require a strong majority so we don't alter legitimately customized documents.
        return (Double(inflatedMatches) / Double(checkedRuns)) >= 0.6
    }
    
    // MARK: - StyleSheet Initialization
    
    /// Initialize stylesheets in the model context if none exist
    static func initializeStyleSheetsIfNeeded(context: ModelContext) {
        #if DEBUG
        print("🔧 initializeStyleSheetsIfNeeded called")
        #endif
        
        // Check if we already have a system stylesheet
        let systemDescriptor = FetchDescriptor<StyleSheet>(
            predicate: #Predicate { $0.isSystemStyleSheet == true }
        )
        let existingSystemSheets = (try? context.fetch(systemDescriptor)) ?? []
        
        #if DEBUG
        print("🔧 Found \(existingSystemSheets.count) system stylesheets")
        #endif
        
        // Fix categories in existing stylesheets
        for sheet in existingSystemSheets {
            fixStyleCategories(in: sheet, context: context)
            migrateBodyStyleDefinitionSizes(in: sheet, context: context)
            migrateListStyleDefinitionSizes(in: sheet, context: context)
            migrateFirstParagraphStyleIfNeeded(in: sheet)
        }
        
        // Also fix all project stylesheets (not just system ones)
        let allSheetsDescriptor = FetchDescriptor<StyleSheet>()
        if let allSheets = try? context.fetch(allSheetsDescriptor) {
            for sheet in allSheets {
                if !existingSystemSheets.contains(where: { $0.id == sheet.id }) {
                    fixStyleCategories(in: sheet, context: context)
                    migrateBodyStyleDefinitionSizes(in: sheet, context: context)
                    migrateListStyleDefinitionSizes(in: sheet, context: context)
                    migrateFirstParagraphStyleIfNeeded(in: sheet)
                }
            }
        }
        
        // Do not delete duplicate system stylesheet rows automatically. During sync,
        // stylesheet records and their style/project relationships can arrive in
        // separate batches; deleting a duplicate sheet here can cascade-delete valid
        // text styles that are still waiting for relationships to settle.
        if existingSystemSheets.count > 1 {
            #if DEBUG
            print("⚠️ Found \(existingSystemSheets.count) system stylesheets - leaving duplicates untouched during automatic maintenance")
            #endif
        }
        
        // If we have an existing system stylesheet, check if it has image styles
        if let existingSheet = existingSystemSheets.first {
            #if DEBUG
            print("📐 System stylesheet already exists")
            #endif
            
            // Check if it has image styles
            if existingSheet.imageStyles?.isEmpty ?? true {
                #if DEBUG
                print("📐 Adding default image style to existing stylesheet...")
                #endif
                
                let defaultImageStyle = ImageStyle.createDefault()
                defaultImageStyle.styleSheet = existingSheet
                context.insert(defaultImageStyle)
                
                if existingSheet.imageStyles == nil {
                    existingSheet.imageStyles = [defaultImageStyle]
                } else {
                    existingSheet.imageStyles?.append(defaultImageStyle)
                }
                
                do {
                    Task { @MainActor in WriteCoalescer.shared?.requestSave() }
                    #if DEBUG
                    print("✅ Added default image style to existing stylesheet")
                    #endif
                }
            } else {
                #if DEBUG
                print("📐 System stylesheet already has \(existingSheet.imageStyles?.count ?? 0) image styles")
                #endif
            }
            return
        }
        
        #if DEBUG
        print("📐 Creating default stylesheet...")
        #endif
        
        // Create default stylesheet
        let defaultSheet = createDefaultStyleSheet()
        context.insert(defaultSheet)
        
        // Insert all text styles into context
        if let textStyles = defaultSheet.textStyles {
            for style in textStyles {
                context.insert(style)
            }
        }
        
        // Insert all image styles into context
        if let imageStyles = defaultSheet.imageStyles {
            for style in imageStyles {
                context.insert(style)
            }
        }
        
        // Save context
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        #if DEBUG
        print("📐 Default stylesheet created successfully with \(defaultSheet.textStyles?.count ?? 0) text styles and \(defaultSheet.imageStyles?.count ?? 0) image styles")
        #endif
    }

    /// Migrates body definition sizes to current defaults (12/11/10)
    /// while preserving user-customized values.
    private static func migrateBodyStyleDefinitionSizes(in stylesheet: StyleSheet, context: ModelContext) {
        guard let styles = stylesheet.textStyles else { return }

        let targets: [(names: [String], legacySizes: [CGFloat], to: CGFloat)] = [
            ([UIFont.TextStyle.body.rawValue], [17], 12),
            ([UIFont.TextStyle.callout.rawValue], [16], 11),
            ([UIFont.TextStyle.subheadline.rawValue, "UICTFontTextStyleSubheadline"], [14], 10)
        ]

        var didUpdate = false

        for target in targets {
            guard let style = styles.first(where: { target.names.contains($0.name) }) else { continue }
            if target.legacySizes.contains(where: { abs(style.fontSize - $0) < 0.01 }) {
                style.fontSize = target.to
                didUpdate = true
            }
        }

        // Fallback for legacy/mis-labeled rows in older stylesheets: normalize by
        // canonical display names only for known legacy/swap values.
        for style in styles {
            let displayName = style.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            switch displayName {
            case "Body":
                if abs(style.fontSize - 17) < 0.01 || abs(style.fontSize - 11) < 0.01 {
                    style.fontSize = 12
                    didUpdate = true
                }
            case "Body 1":
                if abs(style.fontSize - 16) < 0.01 || abs(style.fontSize - 12) < 0.01 {
                    style.fontSize = 11
                    didUpdate = true
                }
            case "Body 2":
                if abs(style.fontSize - 14) < 0.01 {
                    style.fontSize = 10
                    didUpdate = true
                }
            default:
                break
            }
        }

        if didUpdate {
            stylesheet.modifiedDate = Date()
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        }
    }

    /// Migrates built-in list style definition sizes from legacy 17pt to 12pt
    /// without overriding user-customized list sizes.
    private static func migrateListStyleDefinitionSizes(in stylesheet: StyleSheet, context: ModelContext) {
        guard let styles = stylesheet.textStyles else { return }

        let listStyleNames = Set(requiredListStyles.map { $0.name })
        var didUpdate = false

        for style in styles where listStyleNames.contains(style.name) {
            if abs(style.fontSize - 17) < 0.01 {
                style.fontSize = 12
                didUpdate = true
            }
        }

        if didUpdate {
            stylesheet.modifiedDate = Date()
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        }
    }

    /// Ensures each stylesheet has at most one first-paragraph style and assigns
    /// a sensible default (Body) when legacy rows predate this feature.
    private static func migrateFirstParagraphStyleIfNeeded(in stylesheet: StyleSheet) {
        guard let styles = stylesheet.textStyles, !styles.isEmpty else { return }

        if let selected = stylesheet.firstParagraphStyle {
            // Normalize duplicates/sync artifacts to one deterministic selection.
            stylesheet.setFirstParagraphStyle(selected)
            return
        }

        if let body = stylesheet.style(named: UIFont.TextStyle.body.rawValue)
            ?? stylesheet.style(named: "UICTFontTextStyleBody") {
            stylesheet.setFirstParagraphStyle(body)
            return
        }

        // Fallback for unusual legacy/custom sheets with no body style.
        if let firstTextLike = styles
            .filter({ $0.styleCategory != .footnote && $0.styleCategory != .list })
            .sorted(by: { $0.displayOrder < $1.displayOrder })
            .first {
            stylesheet.setFirstParagraphStyle(firstTextLike)
        }
    }
    
    // MARK: - Style Migration
    
    /// Update existing stylesheets to enable TOC for heading styles
    /// Called during app launch to ensure existing data has TOC settings
    static func migrateHeadingStylesToTOC(context: ModelContext) {
        // Define which styles should be in TOC and their levels
        let tocConfig: [String: (includeInTOC: Bool, tocLevel: Int)] = [
            "UICTFontTextStyleLargeTitle": (true, 0),  // Large Title - no indent
            "UICTFontTextStyleTitle1": (true, 0),      // Title 1 - no indent
            "UICTFontTextStyleTitle2": (true, 1),      // Title 2 - level 1
            "UICTFontTextStyleTitle3": (true, 2),      // Title 3 - level 2
            "UICTFontTextStyleHeadline": (true, 3)     // Headline - level 3
        ]
        
        // Get all stylesheets
        let descriptor = FetchDescriptor<StyleSheet>()
        guard let sheets = try? context.fetch(descriptor) else {
            return
        }
        
        var updated = false
        
        for sheet in sheets {
            guard let styles = sheet.textStyles else { continue }
            
            for style in styles {
                if let config = tocConfig[style.name] {
                    // Only update if not already configured for TOC
                    if !style.includeInTOC {
                        style.includeInTOC = config.includeInTOC
                        style.tocLevel = config.tocLevel
                        updated = true
                        #if DEBUG
                        print("[StyleSheet Migration] Enabled TOC for style: \(style.displayName) at level \(config.tocLevel)")
                        #endif
                    }
                }
            }
        }
        
        if updated {
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
            #if DEBUG
            print("[StyleSheet Migration] TOC settings migration complete")
            #endif
        }
    }
    
    /// Ensure all heading-category styles have isBold = true
    /// Previously only Headline was set bold; Title 1–3 and Large Title were missed.
    static func migrateHeadingStylesToBold(context: ModelContext) {
        // Style names that should be bold (all heading-category system styles)
        let headingStyleNames: Set<String> = [
            "UICTFontTextStyleTitle0",       // Large Title (alias)
            "UICTFontTextStyleLargeTitle",    // Large Title
            "UICTFontTextStyleTitle1",        // Title 1
            "UICTFontTextStyleTitle2",        // Title 2
            "UICTFontTextStyleTitle3",        // Title 3
            "UICTFontTextStyleHeadline"       // Headline (already bold, but included for safety)
        ]
        
        let descriptor = FetchDescriptor<StyleSheet>()
        guard let sheets = try? context.fetch(descriptor) else { return }
        
        var updated = false
        
        for sheet in sheets {
            guard let styles = sheet.textStyles else { continue }
            
            for style in styles {
                if headingStyleNames.contains(style.name) && !style.isBold {
                    style.isBold = true
                    updated = true
                    #if DEBUG
                    print("[StyleSheet Migration] Set bold for heading style: \(style.displayName)")
                    #endif
                }
            }
        }
        
        if updated {
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
            #if DEBUG
            print("[StyleSheet Migration] Heading bold migration complete")
            #endif
        }
    }
    
    // MARK: - StyleSheet Lookup
    
    /// Get the default stylesheet
    static func getDefaultStyleSheet(context: ModelContext) -> StyleSheet? {
        let descriptor = FetchDescriptor<StyleSheet>(
            predicate: #Predicate { $0.isSystemStyleSheet == true }
        )
        guard let systemSheets = try? context.fetch(descriptor), !systemSheets.isEmpty else {
            return nil
        }

        // Ensure deterministic selection without deleting duplicates. Relationship
        // sync can be incomplete here, so cascade-deleting a stylesheet is unsafe.
        if systemSheets.count > 1,
           let keeper = canonicalSystemStyleSheet(from: systemSheets) {
            return keeper
        }

        return systemSheets.first
    }
    
    /// Get the stylesheet currently assigned to a project, falling back to the
    /// default sheet for read-only rendering when the relationship is absent.
    static func getStyleSheet(for project: Project, context: ModelContext) -> StyleSheet? {
        // Return project's stylesheet if it has one
        if let sheet = project.styleSheet {
            return sheet
        }
        
        // Otherwise get default
        guard let defaultSheet = getDefaultStyleSheet(context: context) else {
            return nil
        }
        
        return defaultSheet
    }
    
    // MARK: - Style Lookup
    
    /// Resolve a text style by name from a project's stylesheet
    /// Falls back to default stylesheet if not found
    static func resolveStyle(
        named name: String,
        for project: Project,
        context: ModelContext
    ) -> TextStyleModel? {
        // 1. Look in project's stylesheet
        if let projectSheet = project.styleSheet,
           let style = projectSheet.style(named: name) {
            return style
        }
        
        // 2. Fall back to default stylesheet
        if let defaultSheet = getDefaultStyleSheet(context: context),
           let style = defaultSheet.style(named: name) {
            return style
        }
        
        // 3. Fall back to body style
        if let defaultSheet = getDefaultStyleSheet(context: context),
           let bodyStyle = defaultSheet.style(named: UIFont.TextStyle.body.rawValue) {
            return bodyStyle
        }
        
        return nil
    }
    
    /// Resolve a text style by UIFont.TextStyle
    static func resolveStyle(
        _ textStyle: UIFont.TextStyle,
        for project: Project,
        context: ModelContext
    ) -> TextStyleModel? {
        return resolveStyle(named: textStyle.rawValue, for: project, context: context)
    }

    // MARK: - Style Reapply

    /// Reapply an updated style definition to all files that reference this style name
    /// in all projects using the provided stylesheet.
    ///
    /// This is used when the user edits a style and chooses "Update Style" so that
    /// manuscript preview/export reflects the new style immediately, even for files
    /// that are not currently open in the editor.
    @discardableResult
    static func reapplyUpdatedStyle(
        styleName: String,
        in styleSheet: StyleSheet,
        context: ModelContext
    ) -> Int {
        let projects = styleSheet.projects ?? []
        guard !projects.isEmpty else { return 0 }

        var updatedFilesCount = 0

        for project in projects {
            updatedFilesCount += reapplyStyleInProject(
                styleName: styleName,
                styleSheet: styleSheet,
                project: project,
                context: context
            )
        }

        if updatedFilesCount > 0 {
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
        }

        return updatedFilesCount
    }

    @discardableResult
    @MainActor
    static func reapplyUpdatedImageStyle(
        _ imageStyle: ImageStyle,
        in styleSheet: StyleSheet,
        context: ModelContext
    ) -> Int {
        var updatedFilesCount = 0
        var relatedImageStyles = styleSheet.imageStyles ?? []
        if !relatedImageStyles.contains(where: { $0.id == imageStyle.id }) {
            relatedImageStyles.append(imageStyle)
        }
        let availableImageStyles = relatedImageStyles.sorted {
            if $0.displayOrder != $1.displayOrder { return $0.displayOrder < $1.displayOrder }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let validStyleNames = Set(availableImageStyles.map(\.name))
        let fallbackStyleName = availableImageStyles.first?.name

        func processFile(_ file: TextFile) {
            guard let version = file.currentVersion,
                  let content = version.attributedContent,
                  content.length > 0 else { return }

            let mutableContent = NSMutableAttributedString(attributedString: content)
            var matchingAttachments: [(ImageAttachment, NSRange)] = []
            mutableContent.enumerateAttribute(
                .attachment,
                in: NSRange(location: 0, length: mutableContent.length)
            ) { value, range, _ in
                guard let attachment = value as? ImageAttachment else { return }
                let usesUpdatedStyle = attachment.imageStyleName == imageStyle.name
                    || (!validStyleNames.contains(attachment.imageStyleName)
                        && fallbackStyleName == imageStyle.name)
                guard usesUpdatedStyle else { return }
                matchingAttachments.append((attachment, range))
            }

            guard !matchingAttachments.isEmpty else { return }
            for (attachment, range) in matchingAttachments {
                imageStyle.apply(to: attachment)
                mutableContent.addAttribute(
                    .paragraphStyle,
                    value: attachment.paragraphStyle(),
                    range: range
                )
            }

            version.attributedContent = mutableContent
            file.modifiedDate = Date()
            updatedFilesCount += 1
        }

        let styleSheetID = styleSheet.id
        let fetchedProjects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        let matchingProjects = fetchedProjects.filter { $0.styleSheet?.id == styleSheetID }
        let projectIDs = Set((matchingProjects.isEmpty ? styleSheet.projects ?? [] : matchingProjects).map(\.id))
        let files = (try? context.fetch(FetchDescriptor<TextFile>())) ?? []

        for file in files where file.parentFolder?.resolvedProject.map({ projectIDs.contains($0.id) }) == true {
            processFile(file)
        }

        if updatedFilesCount > 0 {
            try? WriteCoalescer.shared?.requestSaveAndFlush(reason: "image-style-reapply")
        }
        return updatedFilesCount
    }

    private static func reapplyStyleInProject(
        styleName: String,
        styleSheet: StyleSheet,
        project: Project,
        context: ModelContext
    ) -> Int {
        guard let folders = project.folders else { return 0 }

        var updatedCount = 0

        func processFolder(_ folder: Folder) {
            if let textFiles = folder.textFiles {
                for textFile in textFiles {
                    if reapplyStyleInFile(
                        textFile,
                        styleName: styleName,
                        styleSheet: styleSheet,
                        project: project,
                        context: context
                    ) {
                        updatedCount += 1
                    }
                }
            }

            if let subfolders = folder.folders {
                for subfolder in subfolders {
                    processFolder(subfolder)
                }
            }
        }

        for folder in folders {
            processFolder(folder)
        }

        return updatedCount
    }

    private static func reapplyStyleInFile(
        _ file: TextFile,
        styleName: String,
        styleSheet: StyleSheet,
        project: Project,
        context: ModelContext
    ) -> Bool {
        guard let version = file.currentVersion,
              let attributedString = version.attributedContent,
              attributedString.length > 0,
              let updatedStyle = styleSheet.style(named: styleName)
                ?? resolveStyle(named: styleName, for: project, context: context) else {
            return false
        }

        let updatedAttributes = updatedStyle.generateAttributes()
        guard let updatedBaseFont = updatedAttributes[.font] as? UIFont else { return false }

        let mutable = NSMutableAttributedString(attributedString: attributedString)
        let fullRange = NSRange(location: 0, length: mutable.length)
        var didChange = false

        mutable.enumerateAttribute(.textStyle, in: fullRange, options: []) { value, styleRange, _ in
            guard let value = value as? String, value == styleName else { return }

            mutable.enumerateAttributes(in: styleRange, options: []) { currentAttrs, subrange, _ in
                var newAttrs = updatedAttributes

                let baseTraits = FontFaceResolver.traits(of: updatedBaseFont)
                let bold = currentAttrs[.explicitBold] as? Bool ?? baseTraits.bold
                let italic = currentAttrs[.explicitItalic] as? Bool ?? baseTraits.italic
                newAttrs[.font] = FontFaceResolver.resolvedFont(from: updatedBaseFont, bold: bold, italic: italic)
                if let explicitBold = currentAttrs[.explicitBold] { newAttrs[.explicitBold] = explicitBold }
                if let explicitItalic = currentAttrs[.explicitItalic] { newAttrs[.explicitItalic] = explicitItalic }

                newAttrs[.textStyle] = styleName

                if let attachment = currentAttrs[.attachment] {
                    newAttrs[.attachment] = attachment
                }

                if let poemSectionType = currentAttrs[.poemSectionType] {
                    newAttrs[.poemSectionType] = poemSectionType
                    newAttrs[.foregroundColor] = UIColor.systemGray
                }

                mutable.setAttributes(newAttrs, range: subrange)
            }

            didChange = true
        }

        guard didChange else { return false }

        version.attributedContent = mutable
        file.modifiedDate = Date()
        return true
    }
    
    // MARK: - Style Usage Detection
    
    /// Check if a text style is used in any file within the project
    /// Returns a list of file names that use this style
    static func findStyleUsage(
        style: TextStyleModel,
        in project: Project
    ) -> [String] {
        #if DEBUG
        print("🔍 findStyleUsage: Looking for style '\(style.name)' in project '\(project.name ?? "Untitled")'")
        #endif
        
        var filesUsingStyle: [String] = []
        let styleName = style.name
        
        // Get all folders in the project
        guard let folders = project.folders else {
            #if DEBUG
            print("⚠️ findStyleUsage: No folders in project")
            #endif
            return []
        }
        
        #if DEBUG
        print("📁 findStyleUsage: Found \(folders.count) root folder(s)")
        #endif
        
        // Recursively check all files
        func checkFolder(_ folder: Folder) {
            #if DEBUG
            print("📂 Checking folder: \(folder.name ?? "Untitled")")
            #endif
            
            // Check text files in this folder
            if let textFiles = folder.textFiles {
                #if DEBUG
                print("   \(textFiles.count) file(s) in folder")
                #endif
                for textFile in textFiles {
                    if fileUsesStyle(textFile, styleName: styleName) {
                        filesUsingStyle.append(textFile.name)
                    }
                }
            }
            
            // Check subfolders
            if let subfolders = folder.folders {
                for subfolder in subfolders {
                    checkFolder(subfolder)
                }
            }
        }
        
        // Check each root folder
        for folder in folders {
            checkFolder(folder)
        }
        
        #if DEBUG
        print("✅ findStyleUsage: Found \(filesUsingStyle.count) file(s) using style '\(styleName)'")
        if !filesUsingStyle.isEmpty {
            #if DEBUG
            print("   Files: \(filesUsingStyle.joined(separator: ", "))")
            #endif
        }
        #endif
        
        return filesUsingStyle
    }
    
    /// Check if a text file uses a specific style
    private static func fileUsesStyle(_ file: TextFile, styleName: String) -> Bool {
        // Check current version
        guard let currentVersion = file.currentVersion,
              let attributedString = currentVersion.attributedContent else {
            #if DEBUG
            print("⚠️ fileUsesStyle: No current version or attributed content for file: \(file.name)")
            #endif
            return false
        }
        
        #if DEBUG
        print("🔍 fileUsesStyle: Checking file '\(file.name)' for style '\(styleName)'")
        #if DEBUG
        print("   Content length: \(attributedString.length)")
        #endif
        #endif
        
        // Search for the style attribute in the string
        var foundStyle = false
        let fullRange = NSRange(location: 0, length: attributedString.length)
        
        attributedString.enumerateAttribute(
            NSAttributedString.Key.textStyle,
            in: fullRange,
            options: []
        ) { value, range, stop in
            #if DEBUG
            if let styleValue = value as? String {
                #if DEBUG
                print("   Found style '\(styleValue)' at range \(range)")
                #endif
                if styleValue == styleName {
                    #if DEBUG
                    print("   ✅ MATCH!")
                    #endif
                }
            } else if value != nil {
                #if DEBUG
                print("   Found non-string style value: \(String(describing: value))")
                #endif
            }
            #endif
            
            if let styleValue = value as? String,
               styleValue == styleName {
                foundStyle = true
                stop.pointee = true
            }
        }
        
        #if DEBUG
        print("   Result: \(foundStyle ? "FOUND" : "NOT FOUND")")
        #endif
        
        return foundStyle
    }
    
    /// Check if a style can be safely deleted
    /// Returns nil if safe, or an error message if not
    static func canDeleteStyle(
        _ style: TextStyleModel,
        from project: Project
    ) -> (canDelete: Bool, message: String?) {
        // System styles cannot be deleted
        if style.isSystemStyle {
            return (false, "System styles cannot be deleted.")
        }

        // Check if style is in use
        let filesUsing = findStyleUsage(style: style, in: project)
        
        if filesUsing.isEmpty {
            return (true, nil)
        } else {
            let fileList = filesUsing.prefix(5).joined(separator: ", ")
            let moreCount = filesUsing.count - 5
            let message = "This style is used in \(filesUsing.count) file(s): \(fileList)\(moreCount > 0 ? ", and \(moreCount) more" : "")"
            return (false, message)
        }
    }
    
    /// Delete a style and optionally replace it with another style in all files
    /// If the style is in use and no replacement is provided, this will throw an error
    static func deleteStyle(
        _ style: TextStyleModel,
        replacementStyle: TextStyleModel?,
        from project: Project,
        context: ModelContext
    ) throws {
        // Don't allow deleting system styles
        guard !style.isSystemStyle else {
            throw NSError(domain: "StyleSheetService", code: 1, 
                         userInfo: [NSLocalizedDescriptionKey: "Cannot delete system styles"])
        }
        
        // Check if style is in use
        let filesUsing = findStyleUsage(style: style, in: project)
        
        // If style is in use, replacement is required
        if !filesUsing.isEmpty && replacementStyle == nil {
            throw NSError(domain: "StyleSheetService", code: 2,
                         userInfo: [NSLocalizedDescriptionKey: "Cannot delete style that is in use without providing a replacement"])
        }
        
        // If replacement style is provided, update all files
        if let replacement = replacementStyle {
            replaceStyleInProject(
                oldStyleName: style.name,
                newStyleName: replacement.name,
                in: project,
                context: context
            )
        }
        
        // Remove from stylesheet
        if let stylesheet = style.styleSheet {
            stylesheet.textStyles?.removeAll { $0.id == style.id }
        }
        
        // Delete the style
        context.delete(style)
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    /// Replace all occurrences of one style with another in the project
    private static func replaceStyleInProject(
        oldStyleName: String,
        newStyleName: String,
        in project: Project,
        context: ModelContext
    ) {
        guard let folders = project.folders else { return }
        
        func processFolder(_ folder: Folder) {
            // Process text files
            if let textFiles = folder.textFiles {
                for textFile in textFiles {
                    replaceStyleInFile(textFile, oldStyleName: oldStyleName, newStyleName: newStyleName, context: context)
                }
            }
            
            // Process subfolders
            if let subfolders = folder.folders {
                for subfolder in subfolders {
                    processFolder(subfolder)
                }
            }
        }
        
        for folder in folders {
            processFolder(folder)
        }
    }
    
    /// Replace a style in a single file
    /// This both updates the .textStyle attribute AND applies the new style's formatting
    private static func replaceStyleInFile(
        _ file: TextFile,
        oldStyleName: String,
        newStyleName: String,
        context: ModelContext
    ) {
        guard let currentVersion = file.currentVersion,
              let attributedString = currentVersion.attributedContent,
              let project = file.project,
              let newStyle = resolveStyle(named: newStyleName, for: project, context: context) else {
            return
        }
        
        // Use the Version model's attributedContent getter to properly deserialize
        let mutableString = NSMutableAttributedString(attributedString: attributedString)
        let fullRange = NSRange(location: 0, length: mutableString.length)
        
        // Get the new style's attributes once (for efficiency)
        let newStyleAttributes = newStyle.generateAttributes()
        guard let newFont = newStyleAttributes[NSAttributedString.Key.font] as? UIFont else {
            return
        }
        
        // Replace all occurrences of the old style with the new style
        // AND apply the new style's formatting
        mutableString.enumerateAttribute(
            NSAttributedString.Key.textStyle,
            in: fullRange,
            options: []
        ) { value, range, _ in
            if let styleValue = value as? String,
               styleValue == oldStyleName {
                
                // Update the style name
                mutableString.addAttribute(NSAttributedString.Key.textStyle, value: newStyleName, range: range)
                
                // Apply the new style's formatting attributes
                // Preserve character-level traits (bold, italic) within the paragraph
                mutableString.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
                    var newAttributes = newStyleAttributes
                    if let attachment = attributes[.attachment] {
                        newAttributes[.attachment] = attachment
                        if let paragraphStyle = attributes[.paragraphStyle] {
                            newAttributes[.paragraphStyle] = paragraphStyle
                        }
                    }
                    
                    // Preserve existing font traits
                    let existingFont = attributes[.font] as? UIFont ?? newFont
                    let existingTraits = existingFont.fontDescriptor.symbolicTraits
                    
                    if !existingTraits.isEmpty {
                        if let descriptor = newFont.fontDescriptor.withSymbolicTraits(existingTraits) {
                            newAttributes[.font] = UIFont(descriptor: descriptor, size: 0)
                        } else {
                            newAttributes[.font] = newFont
                        }
                    }
                    
                    mutableString.setAttributes(newAttributes, range: subrange)
                }
            }
        }
        
        // Save back using the Version model's setter
        // This will use AttributedStringSerializer.encode to preserve custom attributes
        currentVersion.attributedContent = mutableString
    }
}
