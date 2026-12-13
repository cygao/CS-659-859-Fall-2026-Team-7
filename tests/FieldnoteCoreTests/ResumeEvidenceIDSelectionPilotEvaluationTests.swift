import CryptoKit
import Foundation
import XCTest
@testable import FieldnoteCore

/// Collects one on-device evidence-ID selection for each of ten synthetic pairs.
final class ResumeEvidenceIDSelectionPilotEvaluationTests: XCTestCase {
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

    private struct PairDataset: Decodable {
        let schemaVersion: Int
        let study: String
        let promptVersion: String
        let selectionMethod: String
        let pairs: [Pair]
    }

    private struct Pair: Decodable {
        let resumeID: String
        let jobID: String
        let targetProfile: String
        let selectionReason: String
        let candidates: [ResumeEvidenceCandidate]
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
        let candidates: [ResumeEvidenceCandidate]
        let modelReturnedIDs: [String]?
        let selectedIDs: [String]?
        let selectionValid: Bool?
        let rawProposal: String?
        let rawResume: String?
        let appVisibleText: String
        let appVisibleResume: String
        let sourceEvidenceValidated: Bool?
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
        let pairDatasetSHA256: String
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
    func testCollectEvidenceIDPairs() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dataPath = env["RESUMETUNE_EVIDENCE_ID_PILOT_DATA_ROOT"],
              let pairPath = env["RESUMETUNE_EVIDENCE_ID_PILOT_PAIRS"],
              let outputPath = env["RESUMETUNE_EVIDENCE_ID_PILOT_OUTPUT"] else {
            throw XCTSkip("Opt-in on-device pilot; use evaluation/scripts/run-evidence-id-pilot.sh.")
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            XCTFail("Choose a new output file.")
            return
        }

        let dataURL = URL(fileURLWithPath: dataPath)
        let resumeBytes = try Data(contentsOf: dataURL.appendingPathComponent("resumes.json"))
        let jobBytes = try Data(contentsOf: dataURL.appendingPathComponent("jobs.json"))
        let pairBytes = try Data(contentsOf: URL(fileURLWithPath: pairPath))
        let resumes = try JSONDecoder().decode(ResumeDataset.self, from: resumeBytes).resumes
        let jobs = try JSONDecoder().decode(JobDataset.self, from: jobBytes).jobs
        let pairDataset = try JSONDecoder().decode(PairDataset.self, from: pairBytes)
        XCTAssertEqual(pairDataset.schemaVersion, 1)
        XCTAssertEqual(resumes.count, 10)
        XCTAssertEqual(jobs.count, 5)
        let expectedPairCount = Int(env["RESUMETUNE_EVIDENCE_ID_PILOT_EXPECTED_PAIRS"] ?? "10") ?? -1
        XCTAssertEqual(pairDataset.pairs.count, expectedPairCount)
        XCTAssertEqual(Set(resumes.map(\.id)).count, 10)
        XCTAssertEqual(Set(jobs.map(\.id)).count, 5)
        XCTAssertEqual(Set(pairDataset.pairs.map(\.resumeID)).count, 10)
        let observedPairs = Set(pairDataset.pairs.map { "\($0.resumeID)/\($0.jobID)" })
        XCTAssertEqual(observedPairs.count, pairDataset.pairs.count)
        if expectedPairCount == 50 {
            XCTAssertEqual(observedPairs, Set(resumes.flatMap { resume in
                jobs.map { "\(resume.id)/\($0.id)" }
            }))
        }

        let resumeByID = Dictionary(uniqueKeysWithValues: resumes.map { ($0.id, $0) })
        let jobByID = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0) })
        let service = AppleResumeSuggestionService()
        if let reason = service.unavailableReason { throw XCTSkip(reason) }
        let formatter = ISO8601DateFormatter()
        let startedAt = formatter.string(from: Date())
        var records: [Record] = []
        records.reserveCapacity(pairDataset.pairs.count)

        for pair in pairDataset.pairs {
            guard let resume = resumeByID[pair.resumeID],
                  let job = jobByID[pair.jobID],
                  resume.synthetic else {
                XCTFail("Each pair must name a synthetic resume and an existing job.")
                continue
            }
            guard let targetRange = resume.fullText.range(of: pair.targetProfile),
                  resume.fullText[targetRange.upperBound...].range(of: pair.targetProfile) == nil else {
                XCTFail("The target profile must appear once in \(pair.resumeID).")
                continue
            }
            guard pair.candidates.count >= 3,
                  Set(pair.candidates.map(\.id)).count == pair.candidates.count,
                  pair.candidates.allSatisfy({
                      resume.fullText.contains($0.sourceContext)
                          && resume.fullText.contains($0.sourceQuote)
                  }) else {
                XCTFail("Candidate contexts and quotes must be unique and source-backed for \(pair.resumeID).")
                continue
            }

            do {
                let result = try await service.selectEvidenceIDsForPilot(
                    sourceText: resume.fullText,
                    currentProfile: pair.targetProfile,
                    candidates: pair.candidates,
                    jobContext: job.evaluationContext
                )
                XCTAssertTrue(result.selectionValid, "The model must return only supplied evidence IDs.")
                XCTAssertTrue(result.sourceEvidenceValidated, "Selected evidence must pass exact-source checks.")
                let candidateByID = Dictionary(uniqueKeysWithValues: pair.candidates.map { ($0.id, $0) })
                for id in result.selectedIDs {
                    guard let candidate = candidateByID[id] else {
                        XCTFail("A selected ID must exist in the candidate catalog.")
                        continue
                    }
                    XCTAssertTrue(resume.fullText.contains(candidate.sourceContext))
                    XCTAssertTrue(resume.fullText.contains(candidate.sourceQuote))
                    XCTAssertTrue(result.proposedText.contains(candidate.sourceContext))
                    XCTAssertTrue(result.proposedText.contains(candidate.sourceQuote))
                }
                let appVisibleText = result.sourceEvidenceValidated
                    ? result.proposedText
                    : pair.targetProfile
                records.append(Record(
                    resumeID: resume.id,
                    resumeName: resume.name,
                    jobID: job.id,
                    company: job.company,
                    title: job.title,
                    selectionReason: pair.selectionReason,
                    sourceResume: resume.fullText,
                    originalResume: resume.fullText,
                    originalText: pair.targetProfile,
                    jobPosting: job.fullText,
                    jobContext: job.evaluationContext,
                    candidates: pair.candidates,
                    modelReturnedIDs: result.modelReturnedIDs,
                    selectedIDs: result.selectedIDs,
                    selectionValid: result.selectionValid,
                    rawProposal: result.proposedText,
                    rawResume: replacing(pair.targetProfile, with: result.proposedText, in: resume.fullText),
                    appVisibleText: appVisibleText,
                    appVisibleResume: replacing(pair.targetProfile, with: appVisibleText, in: resume.fullText),
                    sourceEvidenceValidated: result.sourceEvidenceValidated,
                    error: nil
                ))
            } catch {
                records.append(Record(
                    resumeID: resume.id,
                    resumeName: resume.name,
                    jobID: job.id,
                    company: job.company,
                    title: job.title,
                    selectionReason: pair.selectionReason,
                    sourceResume: resume.fullText,
                    originalResume: resume.fullText,
                    originalText: pair.targetProfile,
                    jobPosting: job.fullText,
                    jobContext: job.evaluationContext,
                    candidates: pair.candidates,
                    modelReturnedIDs: nil,
                    selectedIDs: nil,
                    selectionValid: nil,
                    rawProposal: nil,
                    rawResume: nil,
                    appVisibleText: pair.targetProfile,
                    appVisibleResume: resume.fullText,
                    sourceEvidenceValidated: nil,
                    error: String(describing: error)
                ))
            }
        }

        let run = Run(
            schemaVersion: 1,
            study: pairDataset.study,
            promptVersion: pairDataset.promptVersion,
            temperature: 0.0,
            selectionMethod: pairDataset.selectionMethod,
            resumeDatasetSHA256: sha256(resumeBytes),
            jobDatasetSHA256: sha256(jobBytes),
            pairDatasetSHA256: sha256(pairBytes),
            serviceSHA256: env["RESUMETUNE_EVIDENCE_ID_PILOT_SERVICE_SHA256"] ?? "unknown",
            guardSHA256: env["RESUMETUNE_EVIDENCE_ID_PILOT_GUARD_SHA256"] ?? "unknown",
            testSHA256: env["RESUMETUNE_EVIDENCE_ID_PILOT_TEST_SHA256"] ?? "unknown",
            scriptSHA256: env["RESUMETUNE_EVIDENCE_ID_PILOT_SCRIPT_SHA256"] ?? "unknown",
            sourceRevision: env["RESUMETUNE_EVIDENCE_ID_PILOT_REVISION"] ?? "unknown",
            sourceState: env["RESUMETUNE_EVIDENCE_ID_PILOT_SOURCE_STATE"] ?? "unknown",
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            provider: service.providerDescription,
            generationInstructions: AppleResumeSuggestionService.evidenceIDSelectionInstructions,
            generationInputTemplate: AppleResumeSuggestionService.evidenceIDSelectionInputTemplate,
            startedAt: startedAt,
            completedAt: formatter.string(from: Date()),
            records: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(run).write(to: outputURL, options: .atomic)
        XCTAssertEqual(records.count, expectedPairCount)
        XCTAssertEqual(records.filter { $0.error != nil }.count, 0, "Failed generations remain in the run file.")
    }

    private func replacing(_ target: String, with replacement: String, in source: String) -> String {
        guard let range = source.range(of: target) else { return source }
        return source.replacingCharacters(in: range, with: replacement)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
