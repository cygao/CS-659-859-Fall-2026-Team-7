import Foundation
import XCTest
@testable import FieldnoteCore

final class CheckpointIntegrationTests: XCTestCase {
    @MainActor
    func testJobAndAppleSuggestionPersistAcrossRepositoryReopen() async throws {
        let model = AppleResumeSuggestionService()
        if let reason = model.unavailableReason {
            throw XCTSkip(reason)
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let jobsURL = folder.appendingPathComponent("jobs.json")
        let resumesURL = folder.appendingPathComponent("resumes.json")
        let jobs = try LocalJSONApplicationRepository(fileURL: jobsURL, seedExamples: false)
        let resumes = try LocalJSONResumeRepository(fileURL: resumesURL)

        let input = JobFormInput(company: "Example Analytics", title: "Junior Analyst",
                                 description: "Use Python and SQL to build dashboards.")
        XCTAssertTrue(input.validationErrors().isEmpty)
        let added = try jobs.saveApplication(input.makeApplication(), expectedUpdatedAt: nil)
        XCTAssertEqual(added.status, .interested)
        var moved = added
        moved.status = .applied
        let savedJob = try jobs.saveApplication(moved, expectedUpdatedAt: added.updatedAt)

        let source = "Built a class dashboard using Python and SQL."
        let master = try resumes.saveMasterResume(name: "Synthetic resume", content: source,
                                                 expectedMasterResume: nil)
        let output = try await model.suggest(sourceText: source, jobContext: savedJob.description)
        XCTAssertFalse(output.proposedText.isEmpty)
        XCTAssertFalse(output.rationale.isEmpty)
        let suggestions = try resumes.generateSuggestions(for: savedJob, using: CapturedModelOutput(
            master: master, applicationID: savedJob.id, source: source, output: output))
        XCTAssertEqual(suggestions.count, 1)
        XCTAssertEqual(suggestions[0].decision, .pending)
        XCTAssertThrowsError(try resumes.saveTailoredResume(applicationID: savedJob.id,
                                                          expectedSuggestions: suggestions))
        try resumes.decideSuggestion(id: suggestions[0].id, decision: .accepted)
        let reviewed = try resumes.listSuggestions(applicationID: savedJob.id)
        let tailored = try resumes.saveTailoredResume(applicationID: savedJob.id, expectedSuggestions: reviewed)

        let reopenedJobs = try LocalJSONApplicationRepository(fileURL: jobsURL, seedExamples: false)
        let reopenedResumes = try LocalJSONResumeRepository(fileURL: resumesURL)
        XCTAssertEqual(try reopenedJobs.listApplications(), [savedJob])
        XCTAssertEqual(try reopenedResumes.loadMasterResume(), master)
        XCTAssertEqual(try reopenedResumes.loadTailoredResumes(applicationID: savedJob.id), [tailored])
        XCTAssertEqual(tailored.content, output.proposedText)
        XCTAssertEqual(tailored.sourceResumeContent, source)
        XCTAssertEqual(tailored.acceptedSuggestionIDs, [suggestions[0].id])
    }
}

private struct CapturedModelOutput: ResumeTailoringService {
    let master: Resume
    let applicationID: UUID
    let source: String
    let output: AppleResumeSuggestion

    func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion] {
        guard resume == master, job.id == applicationID else { throw ResumeWorkflowError.invalidSource }
        return [ResumeSuggestion(applicationID: job.id, sourceResumeID: master.id,
                                 sourceResumeContent: master.content, sourceResumeUpdatedAt: master.updatedAt,
                                 sourceText: source, proposedText: output.proposedText, rationale: output.rationale)]
    }
}
