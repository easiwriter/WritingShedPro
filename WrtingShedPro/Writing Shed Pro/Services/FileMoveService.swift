//
//  FileMoveService.swift
//  Writing Shed Pro
//
//  Created by GitHub Copilot on 2025-11-07.
//  Feature 008a: File Movement System
//

import Foundation
import SwiftData
import UIKit

/// Service for managing file movement operations between folders
/// Handles move, delete to trash, and put back operations
@MainActor
class FileMoveService {
    
    private let modelContext: ModelContext
    private let canModifyContent: @MainActor () -> Bool
    
    init(
        modelContext: ModelContext,
        canModifyContent: @escaping @MainActor () -> Bool = { EntitlementManager.shared.canModifyContent }
    ) {
        self.modelContext = modelContext
        self.canModifyContent = canModifyContent
    }
    
    // MARK: - Move Operations
    
    /// Moves a single file to a destination folder
    /// - Parameters:
    ///   - file: The TextFile to move
    ///   - destination: The destination Folder
    /// - Throws: FileMoveError if the move is invalid
    func moveFile(_ file: TextFile, to destination: Folder) throws {
        try requireModificationAccess()
        try validateMove(file, to: destination)
        
        // Check for name conflict and auto-rename if needed
        if destination.textFiles?.contains(where: { $0.name == file.name && $0.id != file.id }) == true {
            file.name = generateUniqueName(baseName: file.name, in: destination)
        }
        
        // Perform the move
        file.parentFolder = destination
        file.modifiedDate = Date()
        
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    /// Moves multiple files to a destination folder
    /// - Parameters:
    ///   - files: Array of TextFiles to move
    ///   - destination: The destination Folder
    /// - Throws: FileMoveError if any move is invalid
    func moveFiles(_ files: [TextFile], to destination: Folder) throws {
        try requireModificationAccess()
        // Validate all files first (atomic - all succeed or all fail)
        for file in files {
            try validateMove(file, to: destination)
        }
        
        // Perform all moves
        for file in files {
            file.parentFolder = destination
            file.modifiedDate = Date()
        }
        
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    // MARK: - Folder Move Operations
    
    /// Moves a folder to a new parent folder
    /// - Parameters:
    ///   - folder: The Folder to move
    ///   - destination: The destination Folder (new parent)
    /// - Throws: FileMoveError if the move is invalid
    func moveFolder(_ folder: Folder, to destination: Folder) throws {
        try requireModificationAccess()
        // Validate: Can't move folder into itself
        guard folder.id != destination.id else {
            throw FileMoveError.cannotMoveToSelf
        }
        
        // Validate: Can't move folder into one of its own descendants
        if isDescendant(destination, of: folder) {
            throw FileMoveError.cannotMoveToDescendant
        }
        
        // Validate: Must be in same project
        guard folder.project?.id == destination.project?.id else {
            throw FileMoveError.differentProjects
        }
        
        // Check for name conflict and auto-rename if needed
        if destination.folders?.contains(where: { $0.name == folder.name && $0.id != folder.id }) == true {
            folder.name = generateUniqueFolderName(baseName: folder.name, in: destination)
        }
        
        // Perform the move
        folder.parentFolder = destination
        
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    /// Checks if potentialDescendant is a descendant of ancestor
    private func isDescendant(_ potentialDescendant: Folder, of ancestor: Folder) -> Bool {
        var current: Folder? = potentialDescendant.parentFolder
        while let parent = current {
            if parent.id == ancestor.id {
                return true
            }
            current = parent.parentFolder
        }
        return false
    }
    
    /// Generates a unique folder name in the destination
    private func generateUniqueFolderName(baseName: String?, in destination: Folder) -> String {
        let base = baseName ?? "Folder"
        var counter = 1
        var candidateName = base
        
        while destination.folders?.contains(where: { $0.name == candidateName }) == true {
            counter += 1
            candidateName = "\(base) \(counter)"
        }
        
        return candidateName
    }
    
    // MARK: - Delete to Trash Operations
    
    /// Deletes a file by moving it to Trash
    /// Creates a TrashItem to track the original location for Put Back
    /// - Parameter file: The TextFile to delete
    /// - Throws: FileMoveError if the file or project is invalid
    func deleteFile(_ file: TextFile) throws {
        try requireModificationAccess()
        guard let originalFolder = file.parentFolder else {
            throw FileMoveError.invalidSourceFolder
        }
        
        guard let project = originalFolder.project else {
            throw FileMoveError.projectNotFound
        }
        
        // Create TrashItem before modifying file
        let trashItem = TrashItem(
            textFile: file,
            originalFolder: originalFolder,
            project: project
        )
        modelContext.insert(trashItem)
        
        // Remove from original folder
        if let scene = file.scene {
            scene.moveToTrash()
            scene.modifiedDate = Date()
        }
        file.parentFolder = nil
        file.modifiedDate = Date()
        
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    /// Deletes multiple files by moving them to Trash
    /// - Parameter files: Array of TextFiles to delete
    /// - Throws: FileMoveError if any file is invalid
    func deleteFiles(_ files: [TextFile]) throws {
        try requireModificationAccess()
        // Validate all files first
        for file in files {
            guard file.parentFolder != nil else {
                throw FileMoveError.invalidSourceFolder
            }
        }
        
        // Create TrashItems and delete all files
        for file in files {
            guard let originalFolder = file.parentFolder,
                  let project = originalFolder.project else {
                throw FileMoveError.projectNotFound
            }
            
            let trashItem = TrashItem(
                textFile: file,
                originalFolder: originalFolder,
                project: project
            )
            modelContext.insert(trashItem)
            
            if let scene = file.scene {
                scene.moveToTrash()
                scene.modifiedDate = Date()
            }
            file.parentFolder = nil
            file.modifiedDate = Date()
        }
        
        Task { @MainActor in WriteCoalescer.shared?.requestSave() }
    }
    
    /// Permanently deletes multiple files without moving to Trash
    /// Also cleans up any index entry references in those files
    /// - Parameter files: Array of TextFiles to permanently delete
    /// - Throws: FileMoveError if any file is invalid
    func deleteFilesPermanently(_ files: [TextFile]) throws {
        try requireModificationAccess()
        guard EnsemblesSaveGate.canSaveNow(
            reason: "file-move-permanent-delete",
            context: modelContext
        ) else {
            let ensemblesContainer = Write_App.activeEnsemblesContainer
            throw EnsemblesSaveGateError.syncBusy(
                reason: "file-move-permanent-delete",
                attached: ensemblesContainer?.isAttached ?? false,
                activity: ensemblesContainer.map { String(describing: $0.currentActivity) } ?? "none"
            )
        }

        var affectedFolders: [Folder] = []

        for file in files {
            if let scene = file.scene {
                modelContext.delete(scene)
            }
            if let parentFolder = file.parentFolder {
                affectedFolders.append(parentFolder)
                parentFolder.textFiles = (parentFolder.textFiles ?? []).filter { $0.id != file.id }
            }
            file.parentFolder = nil

            // Clean up index entry references before deleting
            cleanupIndexReferences(for: file)
            modelContext.delete(file)
        }

        modelContext.processPendingChanges()
        for folder in affectedFolders {
            folder.textFiles = (folder.textFiles ?? []).filter { !$0.isDeleted }
        }

        // Permanent deletes must persist immediately so the file cannot
        // reappear after relaunch if the coalescer is unavailable or delayed.
        try EnsemblesSaveGate.save(modelContext, reason: "file-move-permanent-delete")
    }
    
    /// Cleans up index entry references when a file is deleted
    /// Call this BEFORE deleting a file to maintain index integrity
    /// - Parameters:
    ///   - file: The file being deleted
    ///   - context: The model context to use for fetching/updating
    static func cleanupIndexReferences(for file: TextFile, context: ModelContext) {
        guard let project = file.parentFolder?.project ?? file.trashItem?.project else {
            return
        }
        
        // Get the file's content to find index markers
        guard let content = file.currentVersion?.attributedContent else {
            return
        }
        
        // Find all index entry IDs referenced in this file's content
        var indexEntryIDs: Set<UUID> = []
        var referenceCountByEntry: [UUID: Int] = [:]
        
        content.enumerateAttribute(.attachment, in: NSRange(location: 0, length: content.length)) { value, _, _ in
            if let attachment = value as? ReferenceAttachment,
               attachment.referenceType == .index {
                let entryID = attachment.entryID
                indexEntryIDs.insert(entryID)
                referenceCountByEntry[entryID, default: 0] += 1
            }
        }
        
        // Update each referenced index entry
        if !indexEntryIDs.isEmpty {
            // Get index entries directly from the project relationship
            let entries = project.indexEntries ?? []
            
            for entry in entries where indexEntryIDs.contains(entry.id) {
                // Remove file from referencing files list
                entry.removeReferencingFile(file.id)
                
                // Decrement reference count by the number of markers in this file
                let countToRemove = referenceCountByEntry[entry.id] ?? 0
                entry.referenceCount = max(0, entry.referenceCount - countToRemove)
                
                #if DEBUG
                print("📑 Cleaned up index entry '\(entry.keyword)': removed \(countToRemove) references from file '\(file.name)'")
                #endif
            }
        }
    }
    
    /// Instance method wrapper for cleanupIndexReferences
    private func cleanupIndexReferences(for file: TextFile) {
        Self.cleanupIndexReferences(for: file, context: modelContext)
    }
    
    // MARK: - Put Back from Trash Operations
    
    /// Restores a file from Trash to its original folder
    /// Falls back to Draft folder if original folder no longer exists
    /// - Parameter trashItem: The TrashItem to restore
    /// - Throws: FileMoveError if restoration fails
    /// - Returns: (restoredToOriginal: Bool, folder: Folder) - indicates if restored to original or Draft
    @discardableResult
    func putBack(_ trashItem: TrashItem) throws -> (restoredToOriginal: Bool, folder: Folder) {
        try requireModificationAccess()
        guard let file = trashItem.textFile else {
            throw FileMoveError.fileNotFound
        }
        
        guard let project = trashItem.project else {
            throw FileMoveError.projectNotFound
        }
        
        // Try to restore to original folder
        if let originalFolder = trashItem.originalFolder {
            // Original folder still exists - restore there
            // Handle name conflict
            if originalFolder.textFiles?.contains(where: { $0.name == file.name && $0.id != file.id }) == true {
                file.name = generateUniqueName(baseName: file.name, in: originalFolder)
            }
            file.parentFolder = originalFolder
            file.modifiedDate = Date()
            modelContext.delete(trashItem)
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
            return (true, originalFolder)
        } else {
            // Original folder deleted - restore to Draft as fallback
            let draftFolder = try findDraftFolder(in: project)
            
            // Handle name conflict in Draft folder
            if draftFolder.textFiles?.contains(where: { $0.name == file.name && $0.id != file.id }) == true {
                file.name = generateUniqueName(baseName: file.name, in: draftFolder)
            }
            file.parentFolder = draftFolder
            file.modifiedDate = Date()
            modelContext.delete(trashItem)
            Task { @MainActor in WriteCoalescer.shared?.requestSave() }
            return (false, draftFolder)
        }
    }
    
    /// Restores multiple files from Trash
    /// - Parameter trashItems: Array of TrashItems to restore
    /// - Throws: FileMoveError if any restoration fails
    /// - Returns: Array of (restoredToOriginal, folder) tuples for each restored file
    @discardableResult
    func putBackMultiple(_ trashItems: [TrashItem]) throws -> [(restoredToOriginal: Bool, folder: Folder)] {
        var results: [(Bool, Folder)] = []
        
        for trashItem in trashItems {
            let result = try putBack(trashItem)
            results.append(result)
        }
        
        return results
    }
    
    // MARK: - Validation

    private func requireModificationAccess() throws {
        guard canModifyContent() else {
            throw FileMoveError.readOnlyAccess
        }
    }
    
    /// Validates whether a file can be moved to a destination folder
    /// - Parameters:
    ///   - file: The TextFile to move
    ///   - destination: The destination Folder
    /// - Throws: FileMoveError if the move is invalid
    func validateMove(_ file: TextFile, to destination: Folder) throws {
        // Check if file exists
        guard file.parentFolder != nil else {
            throw FileMoveError.fileNotFound
        }
        
        // Check if destination is valid
        guard destination.project != nil else {
            throw FileMoveError.invalidDestinationFolder
        }
        
        // Check for cross-project move (not allowed)
        guard file.parentFolder?.project === destination.project else {
            throw FileMoveError.crossProjectMove
        }
        
        // Check if moving to same folder (no-op, but not an error)
        if file.parentFolder === destination {
            // Silent no-op - moving to same folder is harmless
            return
        }
        
        // Check if destination is Trash (can't manually move to Trash - use deleteFile instead)
        if isTrashFolder(destination) {
            throw FileMoveError.cannotMoveToTrash
        }
    }
    
    // MARK: - Helper Methods
    
    /// Finds the Draft folder in a project
    /// - Parameter project: The Project to search
    /// - Returns: The Draft Folder, or nil if not found
    func findDraftFolder(in project: Project) throws -> Folder {
        guard let draftFolder = project.folders?.first(where: { $0.name?.lowercased() == "draft" }) else {
            throw FileMoveError.noDraftFolder
        }
        return draftFolder
    }
    
    /// Checks if a folder is the Trash folder
    /// - Parameter folder: The Folder to check
    /// - Returns: True if folder is Trash
    func isTrashFolder(_ folder: Folder) -> Bool {
        return folder.name?.lowercased() == "trash"
    }
    
    /// Generates a unique name for a file in a folder
    /// Appends (2), (3), etc. until a unique name is found
    /// - Parameters:
    ///   - baseName: The original file name
    ///   - folder: The destination folder
    /// - Returns: A unique name
    func generateUniqueName(baseName: String, in folder: Folder) -> String {
        var counter = 2
        var newName = baseName
        
        // Extract name and extension
        let nameComponents = baseName.split(separator: ".", maxSplits: 1)
        let name = String(nameComponents.first ?? "")
        let ext = nameComponents.count > 1 ? ".\(nameComponents.last!)" : ""
        
        while folder.textFiles?.contains(where: { $0.name == newName }) == true {
            newName = "\(name) (\(counter))\(ext)"
            counter += 1
        }
        
        return newName
    }
}

// MARK: - FileMoveError

/// Errors that can occur during file movement operations
enum FileMoveError: LocalizedError, Equatable {
    case readOnlyAccess
    case fileNotFound
    case folderNotFound
    case projectNotFound
    case invalidSourceFolder
    case invalidDestinationFolder
    case crossProjectMove
    case nameConflict(suggestedName: String)
    case cannotMoveToTrash
    case noDraftFolder
    case cannotMoveToSelf
    case cannotMoveToDescendant
    case differentProjects
    
    var errorDescription: String? {
        switch self {
        case .readOnlyAccess:
            return NSLocalizedString("iap.readOnly.error", comment: "Error when an editing action requires Full Access")
        case .fileNotFound:
            return "File not found"
        case .folderNotFound:
            return "Folder not found"
        case .projectNotFound:
            return "Writing not found"
        case .invalidSourceFolder:
            return "File is not in a folder"
        case .invalidDestinationFolder:
            return "Invalid destination folder"
        case .crossProjectMove:
            return "Cannot move files between different pieces of writing"
        case .nameConflict(let suggestedName):
            return "A file with this name already exists. Suggested name: \(suggestedName)"
        case .cannotMoveToTrash:
            return "Cannot move files directly to Trash. Use the Delete action instead."
        case .noDraftFolder:
            return "Could not find Draft folder for file restoration"
        case .cannotMoveToSelf:
            return "Cannot move a folder into itself"
        case .cannotMoveToDescendant:
            return "Cannot move a folder into one of its subfolders"
        case .differentProjects:
            return "Cannot move folders between different pieces of writing"
        }
    }
    
    var recoverySuggestion: String? {
        switch self {
        case .crossProjectMove:
            return "Files can only be moved within the same writing."
        case .nameConflict(let suggestedName):
            return "Rename the file to '\(suggestedName)' or choose a different name."
        case .cannotMoveToTrash:
            return "Use the Delete button to move files to Trash."
        case .noDraftFolder:
            return "The file will be restored to the Draft folder, but that folder could not be found. Please create a Draft folder in your writing."
        case .cannotMoveToSelf, .cannotMoveToDescendant:
            return "Choose a different destination folder."
        case .differentProjects:
            return "Folders can only be moved within the same writing."
        default:
            return nil
        }
    }
}
