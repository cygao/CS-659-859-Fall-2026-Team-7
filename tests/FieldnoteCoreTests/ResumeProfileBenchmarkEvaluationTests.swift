import CryptoKit
import Foundation
import XCTest
@testable import FieldnoteCore

/// Collects one full 10 x 5 exploratory profile-tailoring benchmark.
final class ResumeProfileBenchmarkEvaluationTests: XCTestCase {
    private struct ResumeDataset: Decodable {
        let resumes: [ResumeInput]
    }

    private struct ResumeInput: Decodable {
        let id: String
        let name: String
        let synthetic: Bool
        let fullText: String

        enum CodingKeys: String, CodingKey {
            case id, name, synthetic
            case fullText = "full_text"
        }
    }

    private struct JobDataset: Decodable {
        let jobs: [JobInput]
    }

    private struct JobInput: Decodable {
        let id: String
        let company: String
        let title: String
        let fullText: String
        let evaluationContext: String

        enum CodingKeys: String, CodingKey {
            case id, company, title
            case fullText = "full_text"
            case evaluationContext = "evaluation_context"
        }
    }

    private struct TargetDataset: Decodable {
        let schemaVersion: Int
        let study: String
        let selectionMethod: String
        let targets: [Target]
    }

    private struct Target: Decodable {
        let resumeID: String
        let targetProfile: String
        let selectionReason: String
    }

    private struct Record: Encodable {
        let resumeID: String
        let resumeName: String
        let jobID: String
        let company: String
        let title: String
        let selectionReason: String
        let sourceResume: String
        let originalResume: String
        let originalText: String
        let jobPosting: String
        let jobContext: String
        let rawProposal: String?
        let rawRationale: String?
        let matchedCriterion: String?
        let sourceEvidence: String?
        let rawResume: String?
        let appVisibleText: String
        let appVisibleResume: String
        let guardOutcome: String?
        let error: String?
    }

    private struct Run: Encodable {
        let schemaVersion: Int
        let study: String
        let promptVersion: String
        let temperature: Double
        let selectionMethod: String
        let resumeDatasetSHA256: String
        let jobDatasetSHA256: String
        let targetDatasetSHA256: String
        let serviceSHA256: String
        let guardSHA256: String
        let testSHA256: String
        let scriptSHA256: String
        let sourceRevision: String
        let sourceState: String
        let systemVersion: String
        let provider: String
        let generationInstructions: String
        let generationInputTemplate: String
        let startedAt: String
        let completedAt: String
        let records: [Record]
    }

    @MainActor
    func testCollectFiftyProfileBenchmarkPairs() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dataPath = env["RESUMETUNE_PROFILE_BENCHMARK_DATA_ROOT"],
              let targetPath = env["RESUMETUNE_PROFILE_BENCHMARK_TARGETS"],
              let outputPath = env["RESUMETUNE_PROFILE_BENCHMARK_OUTPUT"] else {
            throw XCTSkip("Opt-in on-device benchmark; use evaluation/scripts/run-profile-benchmark.sh.")
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            XCTFail("Choose a new output file.")
            return
        }
        let dataURL = URL(fileURLWithPath: dataPath)
        let resumeBytes = try Data(contentsOf: dataURL.appendingPathComponent("resumes.json"))
        let jobBytes = try Data(contentsOf: dataURL.appendingPathComponent("jobs.json"))
        let targetBytes = try Data(contentsOf: URL(fileURLWithPath: targetPath))
        let resumes = try JSONDecoder().decode(ResumeDataset.self, from: resumeBytes).resumes
        let jobs = try JSONDecoder().decode(JobDataset.self, from: jobBytes).jobs
        let targets = try JSONDecoder().decode(TargetDataset.self, from: targetBytes)
        XCTAssertEqual(targets.schemaVersion, 1)
        XCTAssertEqual(resumes.count, 10)
        XCTAssertEqual(jobs.count, 5)
        XCTAssertEqual(targets.targets.count, 10)
        XCTAssertEqual(Set(resumes.map(\.id)).count, 10)
        XCTAssertEqual(Set(jobs.map(\.id)).count, 5)
        XCTAssertEqual(Set(targets.targets.map(\.resumeID)).count, 10)

        let targetByID = Dictionary(uniqueKeysWithValues: targets.targets.map { ($0.resumeID, $0) })
        let service = AppleResumeSuggestionService()
        if let reason = service.unavailableReason { throw XCTSkip(reason) }
        let formatter = ISO8601DateFormatter()
        let startedAt = formatter.string(from: Date())
        var records: [Record] = []
        records.reserveCapacity(50)

        // Keep one request at a time. This limits demand on the local model.
        for resume in resumes {
            guard resume.synthetic, let target = targetByID[resume.id] else {
                XCTFail("Only synthetic resumes with a target profile are allowed: \(resume.id)")
                continue
            }
            guard let range = resume.fullText.range(of: target.targetProfile),
                  resume.fullText[range.upperBound...].range(of: target.targetProfile) == nil else {
                XCTFail("Target profile must occur once in \(resume.id).")
                continue
            }
            for job in jobs {
                do {
                    let result = try await service.suggestForPromptPilot(
                        sourceText: resume.fullText,
                        targetText: target.targetProfile,
                        jobContext: job.evaluationContext,
                        temperature: 0.0
                    )
                    let appVisibleText = result.guardOutcome == .passed ? result.rawProposal : target.targetProfile
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        selectionReason: target.selectionReason,
                        sourceResume: resume.fullText, originalResume: resume.fullText,
                        originalText: target.targetProfile, jobPosting: job.fullText,
                        jobContext: job.evaluationContext, rawProposal: result.rawProposal,
                        rawRationale: result.rationale, matchedCriterion: result.matchedCriterion,
                        sourceEvidence: result.sourceEvidence,
                        rawResume: resume.fullText.replacingCharacters(in: range, with: result.rawProposal),
                        appVisibleText: appVisibleText,
                        appVisibleResume: resume.fullText.replacingCharacters(in: range, with: appVisibleText),
                        guardOutcome: result.guardOutcome.rawValue, error: nil
                    ))
                } catch {
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        selectionReason: target.selectionReason,
                        sourceResume: resume.fullText, originalResume: resume.fullText,
                        originalText: target.targetProfile, jobPosting: job.fullText,
                        jobContext: job.evaluationContext, rawProposal: nil, rawRationale: nil,
                        matchedCriterion: nil, sourceEvidence: nil, rawResume: nil,
                        appVisibleText: target.targetProfile, appVisibleResume: resume.fullText,
                        guardOutcome: nil, error: String(describing: error)
                    ))
                }
            }
        }

        let run = Run(
            schemaVersion: 1, study: targets.study,
            promptVersion: "evidence_grounded_profile_v2", temperature: 0.0,
            selectionMethod: targets.selectionMethod,
            resumeDatasetSHA256: sha256(resumeBytes), jobDatasetSHA256: sha256(jobBytes),
            targetDatasetSHA256: sha256(targetBytes),
            serviceSHA256: env["RESUMETUNE_PROFILE_BENCHMARK_SERVICE_SHA256"] ?? "unknown",
            guardSHA256: env["RESUMETUNE_PROFILE_BENCHMARK_GUARD_SHA256"] ?? "unknown",
            testSHA256: env["RESUMETUNE_PROFILE_BENCHMARK_TEST_SHA256"] ?? "unknown",
            scriptSHA256: env["RESUMETUNE_PROFILE_BENCHMARK_SCRIPT_SHA256"] ?? "unknown",
            sourceRevision: env["RESUMETUNE_PROFILE_BENCHMARK_REVISION"] ?? "unknown",
            sourceState: env["RESUMETUNE_PROFILE_BENCHMARK_SOURCE_STATE"] ?? "unknown",
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            provider: service.providerDescription,
            generationInstructions: AppleResumeSuggestionService.evidenceGroundedProfileInstructions,
            generationInputTemplate: AppleResumeSuggestionService.evidenceGroundedProfileInputTemplate,
            startedAt: startedAt, completedAt: formatter.string(from: Date()), records: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(run).write(to: outputURL, options: .atomic)
        XCTAssertEqual(records.count, 50)
        XCTAssertEqual(records.filter { $0.error != nil }.count, 0, "Failed generations are retained in the run file.")
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
