import XCTest
import Foundation
@testable import FieldnoteCore

final class JobFeatureTests: XCTestCase {
    func testMissingFieldsShowErrors() {
        let input = JobFormInput()
        let errors = input.validationErrors()

        XCTAssertEqual(errors[.company], "Company is required.")
        XCTAssertEqual(errors[.title], "Role title is required.")
        XCTAssertEqual(errors[.description], "Job description is required.")
        XCTAssertNil(errors[.jobURL])
    }

    func testOptionalURLCanBeBlank() {
        let input = JobFormInput(
            company: "Acorn Software",
            title: "Developer",
            description: "Build features"
        )

        XCTAssertTrue(input.validationErrors().isEmpty)
        XCTAssertNil(input.makeApplication().jobURL)
    }

    func testInvalidURLIsRejected() {
        var input = JobFormInput(
            company: "Acorn Software",
            title: "Developer",
            description: "Build features"
        )
        input.jobURL = "careers/acorn"
        XCTAssertNotNil(input.validationErrors()[.jobURL])

        input.jobURL = "https://example.com/jobs"
        XCTAssertNil(input.validationErrors()[.jobURL])
    }

    func testEditPreservesIDAndCreationDate() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let edited = Date(timeIntervalSince1970: 1_700_000_500)
        let job = JobApplication(
            company: "Acorn Software",
            title: "Developer",
            description: "Original description",
            notes: "Keep this note",
            createdAt: created,
            updatedAt: created
        )
        let input = JobFormInput(
            company: "Acorn Software",
            title: "Senior Developer",
            description: "Updated description"
        )
        let result = input.makeApplication(editing: job, now: edited)

        XCTAssertEqual(result.id, job.id)
        XCTAssertEqual(result.createdAt, created)
        XCTAssertEqual(result.updatedAt, edited)
        XCTAssertEqual(result.notes, "Keep this note")
        XCTAssertEqual(result.title, "Senior Developer")
    }

    func testMarkAppliedOnlyChangesTrackingStatus() {
        let input = JobFormInput(
            company: "Acorn Software",
            title: "Developer",
            description: "Build features"
        )
        let job = input.makeApplication(status: .applied)
        XCTAssertEqual(job.status, .applied)
        XCTAssertEqual(job.company, "Acorn Software")
    }

    func testSaveReloadAndUpdateDoesNotDuplicate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("jobs.json")
        let repository = try LocalJSONApplicationRepository(
            fileURL: file,
            seedExamples: false
        )
        XCTAssertEqual(try repository.listApplications().count, 0)

        let created = JobFormInput(
            company: "Acorn Software",
            title: "Developer",
            description: "Build features"
        ).makeApplication()
        try repository.saveApplication(created)

        var edited = created
        edited.title = "Senior Developer"
        edited.status = .applied
        try repository.saveApplication(edited)

        let reloaded = try LocalJSONApplicationRepository(fileURL: file)
        let jobs = try reloaded.listApplications()
        XCTAssertEqual(jobs.count, 1)
        XCTAssertEqual(jobs[0].id, created.id)
        XCTAssertEqual(jobs[0].title, "Senior Developer")
        XCTAssertEqual(jobs[0].status, .applied)
    }

    func testRepositoryRejectsBlankRequiredFieldsWithoutChangingStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try LocalJSONApplicationRepository(fileURL: directory.appendingPathComponent("jobs.json"), seedExamples: false)
        let valid = JobApplication(company: "Acorn", title: "Developer", description: "Build features")
        for field in 0..<3 {
            var invalid = valid
            if field == 0 { invalid.company = " \n\t" }
            if field == 1 { invalid.title = " \n\t" }
            if field == 2 { invalid.description = " \n\t" }
            XCTAssertThrowsError(try repository.saveApplication(invalid))
        }
        XCTAssertTrue(try repository.listApplications().isEmpty)
    }

    func testSavedRecordMatchesReopenedRecordAtSubsecondPrecision() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("jobs.json")
        let repository = try LocalJSONApplicationRepository(fileURL: file, seedExamples: false)
        // This value cannot retain all of its precision when converted to Unix seconds.
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000.0000001)
        let job = JobApplication(company: "Acorn", title: "Developer", description: "Build features",
                                 createdAt: date, updatedAt: date)
        let created = try repository.saveApplication(job, expectedUpdatedAt: nil)
        let reloaded = try LocalJSONApplicationRepository(fileURL: file, seedExamples: false)
        XCTAssertEqual(try reloaded.listApplications(), [created])

        var edited = created
        edited.status = .applied
        let updated = try reloaded.saveApplication(edited, expectedUpdatedAt: created.updatedAt)
        XCTAssertEqual(try repository.listApplications(), [updated])
    }

    func testStaleSaveCannotOverwriteNewerWindowChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("jobs.json")
        let first = try LocalJSONApplicationRepository(fileURL: file, seedExamples: false)
        let second = try LocalJSONApplicationRepository(fileURL: file, seedExamples: false)
        let initial = try first.saveApplication(JobApplication(company: "Acorn", title: "Developer", description: "Build features"))
        var current = try XCTUnwrap(second.listApplications().first)
        current.status = .applied
        let saved = try second.saveApplication(current, expectedUpdatedAt: current.updatedAt)
        var stale = initial
        stale.title = "Outdated title"
        XCTAssertThrowsError(try first.saveApplication(stale, expectedUpdatedAt: initial.updatedAt)) { error in
            XCTAssertEqual(error as? ApplicationRepositoryError, .staleApplication)
        }
        let reloaded = try XCTUnwrap(first.listApplications().first)
        XCTAssertEqual(reloaded.status, .applied)
        XCTAssertEqual(reloaded.title, "Developer")
        XCTAssertEqual(reloaded.updatedAt.timeIntervalSince1970, saved.updatedAt.timeIntervalSince1970)
        var next = reloaded
        next.title = "New title"
        XCTAssertNoThrow(try first.saveApplication(next, expectedUpdatedAt: reloaded.updatedAt))
    }

    func testLegacyISOStoreCanBeLoadedAndUpdated() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("jobs.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([JobApplication(company: "Acorn", title: "Developer", description: "Build features")]).write(to: file)
        let repository = try LocalJSONApplicationRepository(fileURL: file)
        var job = try XCTUnwrap(repository.listApplications().first)
        let revision = job.updatedAt
        job.status = .applied
        XCTAssertNoThrow(try repository.saveApplication(job, expectedUpdatedAt: revision))
        XCTAssertEqual(try repository.listApplications().first?.status, .applied)
    }

    func testFirstLaunchSeedsSyntheticJobs() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("jobs.json")
        let repository = try LocalJSONApplicationRepository(fileURL: file)

        XCTAssertEqual(try repository.listApplications().count, 2)
    }
}
