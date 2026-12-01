import XCTest
import Foundation
@testable import FieldnoteCore

final class ResumeWorkflowTests: XCTestCase {
    private func temporaryRepository() throws -> (LocalJSONResumeRepository, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (try LocalJSONResumeRepository(fileURL: folder.appendingPathComponent("resumes.json")), folder)
    }

    func testAcceptedChangesPersistWithoutChangingMaster() throws {
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let master = try repository.saveMasterResume(name: "Source", content: "Built Python dashboards.\nStudied databases.", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python dashboards")
        let suggestions = try repository.generateSuggestions(for: job)
        XCTAssertEqual(suggestions.count, 2)
        try repository.decideSuggestion(id: suggestions[0].id, decision: .accepted)
        XCTAssertThrowsError(try repository.saveTailoredResume(applicationID: job.id, expectedSuggestions: try repository.listSuggestions(applicationID: job.id)))
        try repository.decideSuggestion(id: suggestions[1].id, decision: .rejected)
        let tailored = try repository.saveTailoredResume(applicationID: job.id, expectedSuggestions: try repository.listSuggestions(applicationID: job.id))
        XCTAssertEqual(tailored.acceptedSuggestionIDs, [suggestions[0].id])
        XCTAssertEqual(tailored.content, "• Built Python dashboards.\nStudied databases.")
        XCTAssertEqual(try repository.loadMasterResume(), master)
        let reloaded = try LocalJSONResumeRepository(fileURL: repository.fileURL)
        XCTAssertEqual(try reloaded.loadTailoredResumes(applicationID: job.id), [tailored])
        XCTAssertEqual(try reloaded.listSuggestions(applicationID: job.id).map(\.decision), [.accepted, .rejected])
    }

    func testReviewUsesOriginalSnapshotAfterMasterChanges() throws {
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try repository.saveMasterResume(name: "Source", content: "Built Python dashboards.", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        let suggestions = try repository.generateSuggestions(for: job)
        try repository.decideSuggestion(id: suggestions[0].id, decision: .accepted)
        let newer = try repository.saveMasterResume(name: "Edited", content: "A newer source.", expectedMasterResume: original)
        let tailored = try repository.saveTailoredResume(applicationID: job.id, expectedSuggestions: try repository.listSuggestions(applicationID: job.id))
        XCTAssertEqual(tailored.sourceResumeContent, original.content)
        XCTAssertEqual(tailored.sourceResumeUpdatedAt, original.updatedAt)
        XCTAssertEqual(tailored.content, "• Built Python dashboards.")
        XCTAssertEqual(try repository.loadMasterResume(), newer)
    }

    func testMissingInputAndAllRejectedCannotSave() throws {
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        XCTAssertThrowsError(try repository.generateSuggestions(for: job))
        XCTAssertThrowsError(try repository.saveMasterResume(name: "Name", content: "  \n", expectedMasterResume: nil))
        try repository.saveMasterResume(name: "Source", content: "Python project", expectedMasterResume: nil)
        let suggestions = try repository.generateSuggestions(for: job)
        for suggestion in suggestions { try repository.decideSuggestion(id: suggestion.id, decision: .rejected) }
        XCTAssertThrowsError(try repository.saveTailoredResume(applicationID: job.id, expectedSuggestions: try repository.listSuggestions(applicationID: job.id)))
    }

    func testSavedSuggestionRemainsAcceptedWhenNewReviewStarts() throws {
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        try repository.saveMasterResume(name: "Source", content: "Python project", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        let original = try repository.generateSuggestions(for: job)
        try repository.decideSuggestion(id: original[0].id, decision: .accepted)
        let saved = try repository.saveTailoredResume(applicationID: job.id, expectedSuggestions: try repository.listSuggestions(applicationID: job.id))
        XCTAssertThrowsError(try repository.decideSuggestion(id: original[0].id, decision: .rejected))
        let newReview = try repository.generateSuggestions(for: job)
        XCTAssertNotEqual(newReview[0].id, original[0].id)
        XCTAssertEqual(try repository.loadTailoredResumes(applicationID: job.id), [saved])
    }

    func testDuplicateVersionIsRejectedAcrossRepositoryInstances() throws {
        let (firstWindow, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        try firstWindow.saveMasterResume(name: "Source", content: "Python project", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        let initial = try firstWindow.generateSuggestions(for: job)
        try firstWindow.decideSuggestion(id: initial[0].id, decision: .accepted)
        let reviewed = try firstWindow.listSuggestions(applicationID: job.id)
        let secondWindow = try LocalJSONResumeRepository(fileURL: firstWindow.fileURL)
        let saved = try firstWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: reviewed)

        XCTAssertThrowsError(try secondWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: reviewed)) { error in
            guard case ResumeWorkflowError.duplicateVersion = error else {
                return XCTFail("Expected duplicateVersion, got \(error)")
            }
        }
        XCTAssertEqual(try secondWindow.loadTailoredResumes(applicationID: job.id), [saved])

        let newReview = try secondWindow.generateSuggestions(for: job)
        try secondWindow.decideSuggestion(id: newReview[0].id, decision: .accepted)
        let secondSaved = try secondWindow.saveTailoredResume(
            applicationID: job.id, expectedSuggestions: try secondWindow.listSuggestions(applicationID: job.id))
        XCTAssertNotEqual(secondSaved.id, saved.id)
        XCTAssertEqual(try firstWindow.loadTailoredResumes(applicationID: job.id).count, 2)
    }

    func testInvalidProviderOutputDoesNotEraseReview() throws {
        struct InvalidService: ResumeTailoringService {
            func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion] {
                [ResumeSuggestion(applicationID: job.id, sourceResumeID: resume.id,
                    sourceResumeContent: resume.content, sourceResumeUpdatedAt: resume.updatedAt,
                    sourceText: "Absent source", proposedText: "New text", rationale: "Invalid")]
            }
        }
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        try repository.saveMasterResume(name: "Source", content: "Python project", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        let original = try repository.generateSuggestions(for: job)
        XCTAssertThrowsError(try repository.generateSuggestions(for: job, using: InvalidService()))
        XCTAssertEqual(try repository.listSuggestions(applicationID: job.id), original)
    }

    func testInitialMasterSaveRejectsAnotherWindowCreation() throws {
        let (firstWindow, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let secondWindow = try LocalJSONResumeRepository(fileURL: firstWindow.fileURL)
        XCTAssertNil(try secondWindow.loadMasterResume())
        let saved = try firstWindow.saveMasterResume(name: "First", content: "First source", expectedMasterResume: nil)
        XCTAssertThrowsError(try secondWindow.saveMasterResume(name: "Second", content: "Other source", expectedMasterResume: nil))
        XCTAssertEqual(try firstWindow.loadMasterResume(), saved)
    }

    func testMasterSaveRejectsStaleWindowRevision() throws {
        let (firstWindow, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try firstWindow.saveMasterResume(name: "Source", content: "Initial source", expectedMasterResume: nil)
        let secondWindow = try LocalJSONResumeRepository(fileURL: firstWindow.fileURL)
        let stale = try secondWindow.loadMasterResume()
        let current = try firstWindow.saveMasterResume(name: "Source", content: "New source", expectedMasterResume: original)
        XCTAssertThrowsError(try secondWindow.saveMasterResume(name: "Stale", content: "Old window edits", expectedMasterResume: stale))
        XCTAssertEqual(try secondWindow.loadMasterResume(), current)
        let retry = try secondWindow.saveMasterResume(name: "Retry", content: "Merged edits", expectedMasterResume: current)
        XCTAssertEqual(try firstWindow.loadMasterResume(), retry)
    }

    func testTailoredSaveRejectsReviewRegeneratedByAnotherWindow() throws {
        let (firstWindow, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        try firstWindow.saveMasterResume(name: "Source", content: "Python project", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python")
        let staleReview = try firstWindow.generateSuggestions(for: job)
        try firstWindow.decideSuggestion(id: staleReview[0].id, decision: .accepted)
        let secondWindow = try LocalJSONResumeRepository(fileURL: firstWindow.fileURL)
        let currentReview = try secondWindow.generateSuggestions(for: job)
        try secondWindow.decideSuggestion(id: currentReview[0].id, decision: .accepted)
        XCTAssertThrowsError(try firstWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: staleReview))
        XCTAssertTrue(try firstWindow.loadTailoredResumes(applicationID: job.id).isEmpty)
        let saved = try firstWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: try firstWindow.listSuggestions(applicationID: job.id))
        XCTAssertEqual(saved.acceptedSuggestionIDs, currentReview.map(\.id))
    }

    func testTailoredSaveRejectsDecisionsChangedInAnotherWindow() throws {
        let (firstWindow, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        try firstWindow.saveMasterResume(name: "Source", content: "Python project\nSQL project", expectedMasterResume: nil)
        let job = JobApplication(company: "Example", title: "Developer", description: "Python SQL")
        let review = try firstWindow.generateSuggestions(for: job)
        try firstWindow.decideSuggestion(id: review[0].id, decision: .accepted)
        try firstWindow.decideSuggestion(id: review[1].id, decision: .rejected)
        let displayed = try firstWindow.listSuggestions(applicationID: job.id)
        let secondWindow = try LocalJSONResumeRepository(fileURL: firstWindow.fileURL)
        try secondWindow.decideSuggestion(id: review[0].id, decision: .rejected)
        try secondWindow.decideSuggestion(id: review[1].id, decision: .accepted)
        XCTAssertThrowsError(try firstWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: displayed))
        XCTAssertTrue(try firstWindow.loadTailoredResumes(applicationID: job.id).isEmpty)
        let reloaded = try firstWindow.listSuggestions(applicationID: job.id)
        let saved = try firstWindow.saveTailoredResume(applicationID: job.id, expectedSuggestions: Array(reloaded.reversed()))
        XCTAssertEqual(saved.acceptedSuggestionIDs, [review[1].id])
    }

    func testCorruptStoreIsNotOverwritten() throws {
        let (repository, folder) = try temporaryRepository()
        defer { try? FileManager.default.removeItem(at: folder) }
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: repository.fileURL)
        XCTAssertThrowsError(try repository.saveMasterResume(name: "Source", content: "Text", expectedMasterResume: nil))
        XCTAssertEqual(try Data(contentsOf: repository.fileURL), corrupt)
    }
}
