//
//  Submission.swift
//  Writing Shed Pro
//
//  Created on 9 November 2025.
//  Feature 008b: Publication Management System
//

import Foundation
import SwiftData

extension Notification.Name {
    static let projectContentCountsDidChange = Notification.Name("projectContentCountsDidChange")
}

@Model
class Submission {
    var id: UUID = UUID()
    var projectId: UUID?
    var publication: Publication?
    var project: Project?
    
    // Feature 008c: Collections support
    var name: String?  // For collections (when publication is nil)
    var collectionDescription: String?  // For collections
    
    // Flag to distinguish collections from submissions (needed for SwiftData predicates)
    // SwiftData predicates cannot reliably check optional relationships like publication == nil
    var isCollection: Bool = false
    
    @Relationship(deleteRule: .cascade, inverse: \SubmittedFile.submission)
    var submittedFiles: [SubmittedFile]? = []
    
    var submittedDate: Date = Date()
    var returnExpectedBy: Date?  // When response is expected
    var returnedOn: Date?  // When response was actually received
    var notes: String?
    
    /// Typical number of days the publication takes to respond (copied from publication at submission time)
    var typicalResponseDays: Int?
    
    /// Optional reminder: the date/time to fire a local notification
    var reminderDate: Date?
    /// The local notification identifier, used to cancel/update the notification
    var reminderNotificationId: String?
    
    var createdDate: Date = Date()
    var modifiedDate: Date = Date()
    
    // User-defined sort order for collections
    var userOrder: Int?
    
    init(
        id: UUID = UUID(),
        publication: Publication? = nil,
        project: Project? = nil,
        submittedDate: Date = Date(),
        notes: String? = nil
    ) {
        self.id = id
        self.publication = publication
        self.project = project
        self.projectId = project?.id
        self.submittedDate = submittedDate
        self.notes = notes
        self.submittedFiles = []
        self.createdDate = Date()
        self.modifiedDate = Date()
        linkInverseRelationships()
    }

    private func linkInverseRelationships() {
        if let project {
            if project.submissions == nil {
                project.submissions = []
            }
            if project.submissions?.contains(where: { $0.id == id }) != true {
                project.submissions?.append(self)
            }
        }

        if let publication {
            if publication.submissions == nil {
                publication.submissions = []
            }
            if publication.submissions?.contains(where: { $0.id == id }) != true {
                publication.submissions?.append(self)
            }
        }
    }
    
    // MARK: - Computed Properties
    
    var fileCount: Int {
        submittedFiles?.count ?? 0
    }
    
    var pendingCount: Int {
        submittedFiles?.filter { $0.submissionStatus == .pending }.count ?? 0
    }
    
    var acceptedCount: Int {
        submittedFiles?.filter { $0.submissionStatus == .accepted }.count ?? 0
    }
    
    var rejectedCount: Int {
        submittedFiles?.filter { $0.submissionStatus == .rejected }.count ?? 0
    }
    
    var overallStatus: OverallStatus {
        let files = submittedFiles ?? []
        guard !files.isEmpty else { return .pending }
        var accepted = 0
        var rejected = 0
        for f in files {
            switch f.submissionStatus {
            case .accepted: accepted += 1
            case .rejected: rejected += 1
            default: break
            }
        }
        let total = files.count
        if accepted == total { return .allAccepted }
        if rejected == total { return .allRejected }
        if accepted > 0 { return .partiallyAccepted }
        return .pending
    }
    
    enum OverallStatus {
        case pending
        case partiallyAccepted
        case allAccepted
        case allRejected
    }
}

@MainActor
enum CollectionSubmissionFileService {
    static func addFiles(
        _ files: [TextFile],
        to collection: PoetryCollection,
        existingCollectionFiles: [TextFile],
        project: Project,
        modelContext: ModelContext
    ) {
        let projectID = project.id
        let relatedSubmissions = existingCollectionFiles
            .flatMap { $0.submittedFiles ?? [] }
            .compactMap(\.submission)
            .filter {
                !$0.isCollection
                    && ($0.projectId == projectID || $0.project?.id == projectID)
            }
        var seenSubmissionIDs = Set<PersistentIdentifier>()
        let uniqueRelatedSubmissions = relatedSubmissions.filter {
            seenSubmissionIDs.insert($0.persistentModelID).inserted
        }
        let modifiedDate = Date()

        for file in files {
            file.addToPoetryCollection(collection)

            for submission in uniqueRelatedSubmissions {
                guard submission.submittedFiles?.contains(where: { $0.textFile?.id == file.id }) != true else {
                    continue
                }

                modelContext.insert(SubmittedFile(
                    submission: submission,
                    textFile: file,
                    version: file.currentVersion,
                    status: .pending,
                    statusDate: submission.submittedDate,
                    project: project
                ))
                submission.modifiedDate = modifiedDate
            }
        }

        collection.modifiedDate = modifiedDate
        project.modifiedDate = modifiedDate
    }

    static func addFiles(
        _ additions: [(file: TextFile, version: Version?)],
        to collection: Submission,
        modelContext: ModelContext
    ) {
        guard collection.isCollection, let project = collection.project else { return }

        let collectionFileIDs = Set(
            (collection.submittedFiles ?? []).compactMap { $0.textFile?.id }
        )
        let relatedSubmissions = (project.submissions ?? []).filter { candidate in
            guard !candidate.isCollection, candidate.id != collection.id else { return false }
            return candidate.submittedFiles?.contains {
                guard let fileID = $0.textFile?.id else { return false }
                return collectionFileIDs.contains(fileID)
            } == true
        }

        let destinations = [collection] + relatedSubmissions
        let modifiedDate = Date()

        for destination in destinations {
            var existingFileIDs = Set(
                (destination.submittedFiles ?? []).compactMap { $0.textFile?.id }
            )

            for addition in additions where !existingFileIDs.contains(addition.file.id) {
                let submittedFile = SubmittedFile(
                    submission: destination,
                    textFile: addition.file,
                    version: addition.version,
                    status: .pending,
                    statusDate: destination.isCollection ? nil : destination.submittedDate,
                    project: project
                )
                modelContext.insert(submittedFile)
                existingFileIDs.insert(addition.file.id)
            }

            destination.modifiedDate = modifiedDate
        }

        project.modifiedDate = modifiedDate
    }
}
