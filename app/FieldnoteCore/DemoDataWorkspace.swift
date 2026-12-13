import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A disposable data location for a single demo session.
/// Each reset creates a new private directory; it does not erase old files.
public struct DemoDataWorkspace {
    public let directoryURL: URL
    public var jobsURL: URL { directoryURL.appendingPathComponent("jobs.json") }
    public var resumeURL: URL { directoryURL.appendingPathComponent("resumes.json") }

    public enum Contents {
        case empty
        case synthetic
    }

    /// Creates a fresh workspace. The normal Fieldnote data is never opened.
    public static func create(contents: Contents) throws -> DemoDataWorkspace {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath().standardizedFileURL
        let directory = temporaryRoot.appendingPathComponent("ResumeTune-demo-\(UUID().uuidString)", isDirectory: true)
        try createPrivateDirectory(at: directory)
        let workspace = DemoDataWorkspace(directoryURL: directory)
        let jobs = try LocalJSONApplicationRepository(fileURL: workspace.jobsURL, seedExamples: contents == .synthetic)
        // Open the file now so an initialization error is reported before switching.
        _ = try jobs.listApplications()
        let resumes = try LocalJSONResumeRepository(fileURL: workspace.resumeURL)
        if contents == .synthetic {
            _ = try resumes.saveMasterResume(
                name: "Synthetic demo resume",
                content: "Built a class dashboard using Python and SQL.\nCreated charts for a course project.",
                expectedMasterResume: nil
            )
        }
        return workspace
    }

    /// Reset means switching to a newly created workspace. The old workspace is
    /// left for the system to clean up, so no user's data is deleted.
    public func reset(contents: Contents) throws -> DemoDataWorkspace {
        try Self.create(contents: contents)
    }

    // Internal so tests can exercise rejection of existing paths and symlinks.
    static func createPrivateDirectory(at directory: URL) throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let candidate = directory.standardizedFileURL
        let name = candidate.lastPathComponent
        let prefix = "ResumeTune-demo-"
        guard candidate.deletingLastPathComponent() == root,
              name.hasPrefix(prefix),
              UUID(uuidString: String(name.dropFirst(prefix.count))) != nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        // mkdir is exclusive: an existing directory or symlink is never reused.
        guard mkdir(candidate.path, mode_t(0o700)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}
