import Foundation
import XCTest
@testable import FieldnoteCore

final class DemoDataWorkspaceTests: XCTestCase {
    func testEmptyAndSyntheticWorkspacesAreIsolatedAndReloadable() throws {
        let empty = try DemoDataWorkspace.create(contents: .empty)
        let seeded = try empty.reset(contents: .synthetic)
        defer {
            try? FileManager.default.removeItem(at: empty.directoryURL)
            try? FileManager.default.removeItem(at: seeded.directoryURL)
        }

        XCTAssertNotEqual(empty.directoryURL, seeded.directoryURL)
        let emptyJobs = try LocalJSONApplicationRepository(fileURL: empty.jobsURL, seedExamples: false)
        let emptyResume = try LocalJSONResumeRepository(fileURL: empty.resumeURL)
        XCTAssertTrue(try emptyJobs.listApplications().isEmpty)
        XCTAssertNil(try emptyResume.loadMasterResume())

        let seededJobs = try LocalJSONApplicationRepository(fileURL: seeded.jobsURL, seedExamples: false)
        let seededResume = try LocalJSONResumeRepository(fileURL: seeded.resumeURL)
        XCTAssertEqual(try seededJobs.listApplications().count, JobSampleData.jobs.count)
        XCTAssertEqual(try seededResume.loadMasterResume()?.name, "Synthetic demo resume")
        XCTAssertTrue(try emptyJobs.listApplications().isEmpty)
        XCTAssertNil(try emptyResume.loadMasterResume())
    }

    func testResetCreatesNewEmptyStateWithoutRemovingPreviousData() throws {
        let first = try DemoDataWorkspace.create(contents: .synthetic)
        let reset = try first.reset(contents: .empty)
        defer {
            try? FileManager.default.removeItem(at: first.directoryURL)
            try? FileManager.default.removeItem(at: reset.directoryURL)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.jobsURL.path))
        XCTAssertFalse(try LocalJSONApplicationRepository(fileURL: first.jobsURL, seedExamples: false).listApplications().isEmpty)
        XCTAssertTrue(try LocalJSONApplicationRepository(fileURL: reset.jobsURL, seedExamples: false).listApplications().isEmpty)
        XCTAssertNil(try LocalJSONResumeRepository(fileURL: reset.resumeURL).loadMasterResume())
    }

    func testDirectoryCreationRejectsOutsidePathsAndExistingSymlinks() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let name = "ResumeTune-demo-\(UUID().uuidString)"
        XCTAssertThrowsError(try DemoDataWorkspace.createPrivateDirectory(at: root.appendingPathComponent("nested/\(name)")))

        let target = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let link = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        defer {
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.removeItem(at: target)
        }
        let marker = target.appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to: marker)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try DemoDataWorkspace.createPrivateDirectory(at: link))
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "keep")
    }
}
