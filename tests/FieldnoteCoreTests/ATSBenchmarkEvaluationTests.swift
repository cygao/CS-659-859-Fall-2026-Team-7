import Foundation
import XCTest
@testable import FieldnoteCore

/// Opt-in collection for the synthetic 10 x 5 course benchmark.
final class ATSBenchmarkEvaluationTests: XCTestCase {
    private struct ResumeDataset: Decodable {
        let schemaVersion: Int
        let resumes: [ResumeInput]
    }

    private struct ResumeInput: Decodable {
        let id: String
        let name: String
        let synthetic: Bool
        let fullText: String
        let evaluationPassage: String

        enum CodingKeys: String, CodingKey {
            case id, name, synthetic
            case fullText = "full_text"
            case evaluationPassage = "evaluation_passage"
        }
    }

    private struct JobDataset: Decodable {
        let schemaVersion: Int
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

    private struct Record: Encodable {
        let resumeID: String
        let resumeName: String
        let jobID: String
        let company: String
        let title: String
        let sourceResume: String
        let originalResume: String
        let originalText: String
        let jobPosting: String
        let jobContext: String
        let rawProposal: String?
        let rawRationale: String?
        let rawResume: String?
        let finalText: String
        let finalResume: String
        let rationale: String?
        let guardOutcome: String?
        let error: String?
    }

    private struct Run: Encodable {
        let schemaVersion: Int
        let study: String
        let resumeDatasetSHA256: String
        let jobDatasetSHA256: String
        let generationProtocolVersion: String
        let suggestionServiceSHA256: String
        let claimGuardSHA256: String
        let collectionTestSHA256: String
        let collectionScriptSHA256: String
        let sourceRevision: String
        let sourceState: String
        let systemVersion: String
        let provider: String
        let inputPassageLimit: Int
        let inputJobContextLimit: Int
        let startedAt: String
        let completedAt: String
        let records: [Record]
    }

    func testBenchmarkDatasetHasExactlyFiftyValidPairs() throws {
        guard let root = ProcessInfo.processInfo.environment["RESUMETUNE_ATS_DATA_ROOT"] else {
            throw XCTSkip("Opt-in collection; use evaluation/scripts/run-ats-benchmark.sh.")
        }
        let rootURL = URL(fileURLWithPath: root)
        let resumes = try JSONDecoder().decode(ResumeDataset.self,
            from: Data(contentsOf: rootURL.appendingPathComponent("resumes.json")))
        let jobs = try JSONDecoder().decode(JobDataset.self,
            from: Data(contentsOf: rootURL.appendingPathComponent("jobs.json")))

        XCTAssertEqual(resumes.resumes.count, 10)
        XCTAssertEqual(jobs.jobs.count, 5)
        XCTAssertEqual(Set(resumes.resumes.map(\.id)).count, 10)
        XCTAssertEqual(Set(jobs.jobs.map(\.id)).count, 5)
        for resume in resumes.resumes {
            XCTAssertTrue(resume.synthetic, "Only synthetic resumes are allowed: \(resume.id)")
            XCTAssertLessThanOrEqual(resume.evaluationPassage.count, 2_000, resume.id)
            XCTAssertEqual(resume.fullText.components(separatedBy: resume.evaluationPassage).count - 1,
                           1, "Selected passage must occur once in \(resume.id)")
        }
        for job in jobs.jobs {
            XCTAssertLessThanOrEqual(job.evaluationContext.count, 4_000, job.id)
            XCTAssertFalse(job.fullText.isEmpty, job.id)
        }
        XCTAssertEqual(resumes.resumes.count * jobs.jobs.count, 50)
    }

    @MainActor
    func testEvaluationCaptureRetainsRawAndGuardedOutput() async throws {
        guard ProcessInfo.processInfo.environment["RESUMETUNE_ATS_EVAL_SMOKE"] == "1" else {
            throw XCTSkip("Set RESUMETUNE_ATS_EVAL_SMOKE=1 to make one synthetic on-device request.")
        }
        let service = AppleResumeSuggestionService()
        if let reason = service.unavailableReason { throw XCTSkip(reason) }
        let source = "Built a course project with Python and SQL."
        let result = try await service.suggestForEvaluation(
            sourceText: source,
            jobContext: "Use Python and SQL to prepare data reports."
        )
        XCTAssertFalse(result.rawProposal.isEmpty)
        XCTAssertFalse(result.rawRationale.isEmpty)
        XCTAssertFalse(result.proposedText.isEmpty)
        if result.guardOutcome == .blocked {
            XCTAssertEqual(result.proposedText, source)
        } else {
            XCTAssertEqual(result.proposedText, result.rawProposal)
        }
    }

    @MainActor
    func testCollectFiftySyntheticATSBenchmarkPairs() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let root = environment["RESUMETUNE_ATS_DATA_ROOT"],
              let outputPath = environment["RESUMETUNE_ATS_OUTPUT"] else {
            throw XCTSkip("Opt-in collection; use evaluation/scripts/run-ats-benchmark.sh.")
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            XCTFail("Choose an output path that does not already exist.")
            return
        }
        let rootURL = URL(fileURLWithPath: root)
        let resumeData = try Data(contentsOf: rootURL.appendingPathComponent("resumes.json"))
        let jobData = try Data(contentsOf: rootURL.appendingPathComponent("jobs.json"))
        let resumes = try JSONDecoder().decode(ResumeDataset.self, from: resumeData)
        let jobs = try JSONDecoder().decode(JobDataset.self, from: jobData)
        guard resumes.resumes.count == 10, jobs.jobs.count == 5 else {
            XCTFail("Expected exactly 10 resumes and 5 jobs.")
            return
        }

        let service = AppleResumeSuggestionService()
        if let reason = service.unavailableReason { throw XCTSkip(reason) }
        let clock = ISO8601DateFormatter()
        let startedAt = clock.string(from: Date())
        var records: [Record] = []
        records.reserveCapacity(50)

        // Run sequentially to keep the on-device model's resource use predictable.
        for resume in resumes.resumes {
            for job in jobs.jobs {
                let originalResume = resume.fullText
                let range = originalResume.range(of: resume.evaluationPassage)
                guard let range,
                      originalResume[range.upperBound...].range(of: resume.evaluationPassage) == nil else {
                    XCTFail("Selected passage must occur once in \(resume.id).")
                    continue
                }
                do {
                    let result = try await service.suggestForEvaluation(
                        sourceText: resume.evaluationPassage,
                        jobContext: job.evaluationContext
                    )
                    let rawResume = originalResume.replacingCharacters(in: range, with: result.rawProposal)
                    let finalResume = originalResume.replacingCharacters(in: range, with: result.proposedText)
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        sourceResume: originalResume, originalResume: originalResume,
                        originalText: resume.evaluationPassage,
                        jobPosting: job.fullText, jobContext: job.evaluationContext,
                        rawProposal: result.rawProposal, rawRationale: result.rawRationale,
                        rawResume: rawResume,
                        finalText: result.proposedText, finalResume: finalResume,
                        rationale: result.rationale, guardOutcome: result.guardOutcome.rawValue,
                        error: nil
                    ))
                } catch {
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        sourceResume: originalResume, originalResume: originalResume,
                        originalText: resume.evaluationPassage,
                        jobPosting: job.fullText, jobContext: job.evaluationContext,
                        rawProposal: nil, rawRationale: nil, rawResume: nil,
                        finalText: resume.evaluationPassage, finalResume: originalResume,
                        rationale: nil, guardOutcome: nil, error: String(describing: error)
                    ))
                }
            }
        }

        let run = Run(
            schemaVersion: 1,
            study: "synthetic_resume_job_tailoring_10x5",
            resumeDatasetSHA256: environment["RESUMETUNE_ATS_RESUME_SHA256"] ?? "unknown",
            jobDatasetSHA256: environment["RESUMETUNE_ATS_JOB_SHA256"] ?? "unknown",
            generationProtocolVersion: "ats-app-polisher-v1",
            suggestionServiceSHA256: environment["RESUMETUNE_ATS_SERVICE_SHA256"] ?? "unknown",
            claimGuardSHA256: environment["RESUMETUNE_ATS_GUARD_SHA256"] ?? "unknown",
            collectionTestSHA256: environment["RESUMETUNE_ATS_TEST_SHA256"] ?? "unknown",
            collectionScriptSHA256: environment["RESUMETUNE_ATS_SCRIPT_SHA256"] ?? "unknown",
            sourceRevision: environment["RESUMETUNE_ATS_REVISION"] ?? "unknown",
            sourceState: environment["RESUMETUNE_ATS_SOURCE_STATE"] ?? "unknown",
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            provider: service.providerDescription,
            inputPassageLimit: 2_000,
            inputJobContextLimit: 4_000,
            startedAt: startedAt,
            completedAt: clock.string(from: Date()),
            records: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(run).write(to: outputURL, options: .atomic)
        let errors = records.filter { $0.error != nil }.count
        print("ATS benchmark generation: \(records.count) pairs, \(errors) errors. Output: \(outputURL.path)")
        XCTAssertEqual(records.count, 50)
        XCTAssertEqual(errors, 0, "Inspect the result file. Failed pairs are retained with error details.")
    }
}
