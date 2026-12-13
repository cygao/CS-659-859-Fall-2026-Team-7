import Foundation

public enum ApplicationRepositoryError: LocalizedError, Equatable {
    case invalidRequiredField(String)
    case staleApplication

    public var errorDescription: String? {
        switch self {
        case .invalidRequiredField(let field): return "\(field) is required."
        case .staleApplication: return "This job changed in another window. Reload it before saving your changes."
        }
    }
}

// Updates require the revision originally loaded by the editor.
public protocol ApplicationRepository {
    func listApplications() throws -> [JobApplication]
    @discardableResult
    func saveApplication(_ application: JobApplication) throws -> JobApplication
    @discardableResult
    func saveApplication(_ application: JobApplication, expectedUpdatedAt: Date?) throws -> JobApplication
}

public final class LocalJSONApplicationRepository: ApplicationRepository {
    public let fileURL: URL
    // Serialize read/modify/write operations across repositories in this process.
    private static let lock = NSLock()

    public init(fileURL: URL? = nil, seedExamples: Bool = true) throws {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.fileURL = support.appendingPathComponent("Fieldnote", isDirectory: true)
                .appendingPathComponent("jobs-demo.json")
        }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if !FileManager.default.fileExists(atPath: self.fileURL.path) {
            try write(seedExamples ? JobSampleData.jobs : [])
        }
    }

    public func listApplications() throws -> [JobApplication] {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return try read()
    }

    private func read() throws -> [JobApplication] {
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            if let seconds = try? value.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            // Preserve compatibility with the original demo's ISO 8601 store.
            let text = try value.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid stored date.")
        }
        return try decoder.decode([JobApplication].self, from: data)
    }

    // The compatibility entry point uses the candidate's revision. Editors that
    // change updatedAt must pass their original revision to the explicit method.
    @discardableResult
    public func saveApplication(_ application: JobApplication) throws -> JobApplication {
        try saveApplication(application, expectedUpdatedAt: application.updatedAt)
    }

    @discardableResult
    public func saveApplication(_ application: JobApplication, expectedUpdatedAt: Date?) throws -> JobApplication {
        for (label, value) in [("Company", application.company), ("Role title", application.title), ("Job description", application.description)] {
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw ApplicationRepositoryError.invalidRequiredField(label)
            }
        }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        var jobs = try read()
        var saved = application
        if let index = jobs.firstIndex(where: { $0.id == application.id }) {
            guard let expectedUpdatedAt,
                  expectedUpdatedAt.timeIntervalSince1970 == jobs[index].updatedAt.timeIntervalSince1970 else {
                throw ApplicationRepositoryError.staleApplication
            }
            saved.updatedAt = Date(timeIntervalSince1970: max(Date().timeIntervalSince1970, jobs[index].updatedAt.timeIntervalSince1970 + 0.001))
            jobs[index] = saved
        } else {
            jobs.append(saved)
        }
        try write(jobs)
        // Date's reference epoch can retain precision that Unix seconds cannot.
        // Return the persisted representation, including both dates, so callers
        // receive the exact revision and record that a later read will produce.
        guard let persisted = try read().first(where: { $0.id == saved.id }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return persisted
    }

    private func write(_ jobs: [JobApplication]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Numeric dates preserve revisions across a save/reload cycle.
        encoder.dateEncodingStrategy = .secondsSince1970
        try encoder.encode(jobs).write(to: fileURL, options: .atomic)
    }
}
