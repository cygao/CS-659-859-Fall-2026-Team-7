import Foundation

public struct Resume: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let content: String
    public let updatedAt: Date
}

public enum SuggestionDecision: String, Codable, CaseIterable, Sendable {
    case pending = "Pending", accepted = "Accepted", rejected = "Rejected"
}

public struct ResumeSuggestion: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let applicationID: UUID
    public let sourceResumeID: UUID
    public let sourceResumeContent: String
    public let sourceResumeUpdatedAt: Date
    public let sourceText: String
    public let proposedText: String
    public let rationale: String
    public fileprivate(set) var decision: SuggestionDecision

    public init(id: UUID = UUID(), applicationID: UUID, sourceResumeID: UUID,
                sourceResumeContent: String, sourceResumeUpdatedAt: Date,
                sourceText: String, proposedText: String, rationale: String) {
        self.id = id
        self.applicationID = applicationID
        self.sourceResumeID = sourceResumeID
        self.sourceResumeContent = sourceResumeContent
        self.sourceResumeUpdatedAt = sourceResumeUpdatedAt
        self.sourceText = sourceText
        self.proposedText = proposedText
        self.rationale = rationale
        self.decision = .pending
    }
}

public struct TailoredResume: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let applicationID: UUID
    public let sourceResumeID: UUID
    public let sourceResumeContent: String
    public let sourceResumeUpdatedAt: Date
    public let content: String
    public let acceptedSuggestionIDs: [UUID]
    public let savedAt: Date
}

public enum ResumeWorkflowError: LocalizedError {
    case missingResume, missingJobDescription, emptyName, emptyContent, missingSuggestion, pendingDecisions, noAcceptedChanges, invalidSource, savedReview, staleRevision, duplicateVersion

    public var errorDescription: String? {
        switch self {
        case .staleRevision: return "Another window changed this resume or review. Reload the saved data before saving again."
        case .duplicateVersion: return "This reviewed version is already saved. Open it under Saved versions."
        case .missingResume: return "Add a master resume before requesting suggestions."
        case .missingJobDescription: return "Add a job description before requesting suggestions."
        case .emptyName: return "Resume name is required."
        case .emptyContent: return "Resume text is required."
        case .missingSuggestion: return "This suggestion is no longer available. Generate suggestions again."
        case .pendingDecisions: return "Accept or reject every suggestion before saving."
        case .noAcceptedChanges: return "Accept at least one suggestion before saving a tailored version."
        case .savedReview: return "This suggestion belongs to a saved version. Generate a new review to make different choices."
        case .invalidSource: return "The source text does not match this review. Generate suggestions again."
        }
    }
}

/// A deterministic formatting preview. This service does not call a language model.
public protocol ResumeTailoringService {
    func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion]
}

public struct MockResumeTailoringService: ResumeTailoringService {
    public static let providerDescription = "Mock suggestions • local formatting rules, no AI model"
    public init() {}

    public func suggest(resume: Resume, job: JobApplication) throws -> [ResumeSuggestion] {
        guard !job.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ResumeWorkflowError.missingJobDescription
        }
        let lines = resume.content.components(separatedBy: .newlines)
        let keywords = Set(job.description.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 }.map(String.init))
        let candidates = lines.enumerated().filter { _, line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && lines.filter { $0 == line }.count == 1
        }.sorted { lhs, rhs in
            func score(_ text: String) -> Int {
                Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)).intersection(keywords).count
            }
            let a = score(lhs.element), b = score(rhs.element)
            return a == b ? lhs.offset < rhs.offset : a > b
        }
        return candidates.prefix(3).map { _, line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let proposed = trimmed.hasPrefix("• ") ? "- " + trimmed.dropFirst(2) : "• " + trimmed
            return ResumeSuggestion(id: UUID(), applicationID: job.id, sourceResumeID: resume.id,
                sourceResumeContent: resume.content, sourceResumeUpdatedAt: resume.updatedAt,
                sourceText: line, proposedText: String(proposed),
                rationale: "Mock preview: format an existing line as a bullet. Lines matching job terms appear first. No facts are added.")
        }
    }
}

public final class LocalJSONResumeRepository {
    private struct Document: Codable {
        var schemaVersion = 1
        var masterResume: Resume?
        var suggestions: [ResumeSuggestion] = []
        var activeSuggestionIDs: [String: [UUID]] = [:]
        var tailoredResumes: [TailoredResume] = []
    }
    private static let lock = NSRecursiveLock()
    public let fileURL: URL

    public init(fileURL: URL? = nil) throws {
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fieldnote", isDirectory: true).appendingPathComponent("resumes.json")
        try Self.lock.withLock {
            if !FileManager.default.fileExists(atPath: self.fileURL.path) { try write(Document()) }
            _ = try read()
        }
    }

    public func loadMasterResume() throws -> Resume? { try Self.lock.withLock { try read().masterResume } }

    @discardableResult
    public func saveMasterResume(name: String, content: String, expectedMasterResume: Resume?) throws -> Resume {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ResumeWorkflowError.emptyName }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ResumeWorkflowError.emptyContent }
        return try Self.lock.withLock {
            var document = try read()
            guard document.masterResume == expectedMasterResume else { throw ResumeWorkflowError.staleRevision }
            let resume = Resume(id: document.masterResume?.id ?? UUID(), name: name, content: content, updatedAt: Date())
            document.masterResume = resume
            try write(document)
            return resume
        }
    }

    @discardableResult
    public func generateSuggestions(for job: JobApplication, using service: any ResumeTailoringService = MockResumeTailoringService()) throws -> [ResumeSuggestion] {
        try Self.lock.withLock {
            var document = try read()
            guard let resume = document.masterResume else { throw ResumeWorkflowError.missingResume }
            let suggestions = try service.suggest(resume: resume, job: job)
            let sourceLines = resume.content.components(separatedBy: .newlines)
            guard !suggestions.isEmpty,
                  Set(suggestions.map(\.id)).count == suggestions.count,
                  Set(suggestions.map(\.sourceText)).count == suggestions.count,
                  suggestions.allSatisfy({ suggestion in
                      suggestion.applicationID == job.id && suggestion.sourceResumeID == resume.id &&
                      suggestion.sourceResumeContent == resume.content && suggestion.sourceResumeUpdatedAt == resume.updatedAt &&
                      suggestion.decision == .pending && sourceLines.filter { $0 == suggestion.sourceText }.count == 1 &&
                      !suggestion.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !suggestion.proposedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !suggestion.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  }) else { throw ResumeWorkflowError.invalidSource }
            document.suggestions += suggestions
            document.activeSuggestionIDs[job.id.uuidString] = suggestions.map(\.id)
            try write(document)
            return suggestions
        }
    }

    public func listSuggestions(applicationID: UUID) throws -> [ResumeSuggestion] {
        try Self.lock.withLock {
            let document = try read()
            let active = Set(document.activeSuggestionIDs[applicationID.uuidString] ?? [])
            return document.suggestions.filter { active.contains($0.id) }
        }
    }

    public func decideSuggestion(id: UUID, decision: SuggestionDecision) throws {
        try Self.lock.withLock {
            var document = try read()
            guard let index = document.suggestions.firstIndex(where: { $0.id == id }) else { throw ResumeWorkflowError.missingSuggestion }
            guard !document.tailoredResumes.contains(where: { $0.acceptedSuggestionIDs.contains(id) }) else {
                throw ResumeWorkflowError.savedReview
            }
            document.suggestions[index].decision = decision
            try write(document)
        }
    }

    @discardableResult
    public func saveTailoredResume(applicationID: UUID, expectedSuggestions: [ResumeSuggestion]) throws -> TailoredResume {
        try Self.lock.withLock {
            var document = try read()
            let active = Set(document.activeSuggestionIDs[applicationID.uuidString] ?? [])
            let suggestions = document.suggestions.filter { active.contains($0.id) }
            guard expectedSuggestions.count == active.count,
                  Set(expectedSuggestions.map(\.id)).count == active.count,
                  expectedSuggestions.sorted(by: { $0.id.uuidString < $1.id.uuidString }) ==
                    suggestions.sorted(by: { $0.id.uuidString < $1.id.uuidString }) else {
                throw ResumeWorkflowError.staleRevision
            }
            guard !suggestions.contains(where: { $0.decision == .pending }) else { throw ResumeWorkflowError.pendingDecisions }
            let accepted = suggestions.filter { $0.decision == .accepted }
            guard let first = accepted.first else { throw ResumeWorkflowError.noAcceptedChanges }
            let acceptedIDs = Set(accepted.map(\.id))
            guard !document.tailoredResumes.contains(where: {
                $0.applicationID == applicationID && Set($0.acceptedSuggestionIDs) == acceptedIDs
            }) else { throw ResumeWorkflowError.duplicateVersion }
            var lines = first.sourceResumeContent.components(separatedBy: .newlines)
            for suggestion in accepted {
                guard suggestion.sourceResumeID == first.sourceResumeID,
                      suggestion.sourceResumeUpdatedAt == first.sourceResumeUpdatedAt,
                      suggestion.sourceResumeContent == first.sourceResumeContent,
                      lines.filter({ $0 == suggestion.sourceText }).count == 1,
                      let index = lines.firstIndex(of: suggestion.sourceText) else { throw ResumeWorkflowError.invalidSource }
                lines[index] = suggestion.proposedText
            }
            let version = TailoredResume(id: UUID(), applicationID: applicationID, sourceResumeID: first.sourceResumeID,
                sourceResumeContent: first.sourceResumeContent, sourceResumeUpdatedAt: first.sourceResumeUpdatedAt,
                content: lines.joined(separator: "\n"), acceptedSuggestionIDs: accepted.map(\.id), savedAt: Date())
            document.tailoredResumes.append(version)
            try write(document)
            return version
        }
    }

    public func loadTailoredResumes(applicationID: UUID) throws -> [TailoredResume] {
        try Self.lock.withLock { try read().tailoredResumes.filter { $0.applicationID == applicationID } }
    }

    private func read() throws -> Document {
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: fileURL))
        guard document.schemaVersion == 1 else { throw ResumeWorkflowError.invalidSource }
        return document
    }

    private func write(_ document: Document) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: fileURL, options: .atomic)
    }
}
