import Foundation
import XCTest
@testable import FieldnoteCore

/// Opt-in pilot for a new, evidence-requesting prompt. Output is experimental,
/// not app content. Run only on synthetic inputs and keep every result.
final class ResumePromptPilotEvaluationTests: XCTestCase {
    private struct ResumeDataset: Decodable {
        let resumes: [ResumeInput]
    }

    private struct ResumeInput: Decodable {
        let id: String
        let name: String
        let fullText: String
        let evaluationPassage: String

        enum CodingKeys: String, CodingKey {
            case id, name
            case fullText = "full_text"
            case evaluationPassage = "evaluation_passage"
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

    private struct Manifest: Decodable {
        let schemaVersion: Int
        let study: String
        let promptVersion: String
        let selectionMethod: String
        let pairs: [Pair]
    }

    private struct Pair: Decodable {
        let resumeID: String
        let jobID: String
        let summaryPassage: String
        let matchedCriterion: String?
        let evidenceText: String?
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
        let promptVersion: String
        let temperature: Double
        let rawProposal: String
        let proposedText: String
        let rationale: String
        let matchedCriterion: String
        let sourceEvidence: String
        let guardOutcome: String
        let proposedResume: String
        let evidenceQuoteExact: Bool
        let rawSelectionExact: Bool
        let criterionExact: Bool
        let referenceValidationPassed: Bool
        let error: String?
    }

    private struct Run: Encodable {
        let schemaVersion: Int
        let study: String
        let promptVersion: String
        let selectionMethod: String
        let sourceRevision: String
        let sourceState: String
        let serviceSHA256: String
        let manifestSHA256: String
        let systemVersion: String
        let provider: String
        let startedAt: String
        let completedAt: String
        let records: [Record]
    }

    @MainActor
    func testCollectPromptPilot() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let rootPath = env["RESUMETUNE_PILOT_DATA_ROOT"],
              let manifestPath = env["RESUMETUNE_PILOT_MANIFEST"],
              let outputPath = env["RESUMETUNE_PILOT_OUTPUT"] else {
            throw XCTSkip("Opt-in on-device pilot; use evaluation/scripts/run-prompt-pilot.sh.")
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            XCTFail("Choose a new pilot output path.")
            return
        }
        let rootURL = URL(fileURLWithPath: rootPath)
        let resumeBytes = try Data(contentsOf: rootURL.appendingPathComponent("resumes.json"))
        let jobBytes = try Data(contentsOf: rootURL.appendingPathComponent("jobs.json"))
        let manifestBytes = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
        let resumes = try JSONDecoder().decode(ResumeDataset.self, from: resumeBytes).resumes
        let jobs = try JSONDecoder().decode(JobDataset.self, from: jobBytes).jobs
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestBytes)
        XCTAssertEqual(manifest.schemaVersion, 1)
        XCTAssertEqual(manifest.pairs.count, 10)
        XCTAssertEqual(Set(manifest.pairs.map(\.resumeID)).count, 10)
        XCTAssertEqual(Set(manifest.pairs.map(\.jobID)).count, 5)

        let resumeByID = Dictionary(uniqueKeysWithValues: resumes.map { ($0.id, $0) })
        let jobByID = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0) })
        let service = AppleResumeSuggestionService()
        if let reason = service.unavailableReason { throw XCTSkip(reason) }
        let formatter = ISO8601DateFormatter()
        let startedAt = formatter.string(from: Date())
        var records: [Record] = []
        let temperatures: [Double] = manifest.promptVersion == "evidence_grounded_profile_v3"
            || manifest.promptVersion == "curated_evidence_profile_v4"
            || manifest.promptVersion == "extractive_selection_profile_v5" ? [0.0] : [0.2, 0.0]
        records.reserveCapacity(manifest.pairs.count * temperatures.count)

        // Keep the pairs and condition order fixed. Run sequentially to limit
        // on-device resource use. The only treatment difference is temperature.
        for pair in manifest.pairs {
            guard let resume = resumeByID[pair.resumeID], let job = jobByID[pair.jobID] else {
                XCTFail("Unknown resume/job pair: \(pair.resumeID) / \(pair.jobID)")
                continue
            }
            let target = pair.summaryPassage
            guard let range = resume.fullText.range(of: target),
                  resume.fullText[range.upperBound...].range(of: target) == nil else {
                XCTFail("Profile passage must occur once in \(resume.id).")
                continue
            }
            for temperature in temperatures {
                do {
                    let result: AppleResumePilotSuggestion
                    if manifest.promptVersion == "extractive_selection_profile_v5" {
                        guard let matchedCriterion = pair.matchedCriterion else {
                            XCTFail("Extractive pilot pair must include a criterion.")
                            continue
                        }
                        result = try await service.suggestForExtractivePilot(
                            sourceText: resume.fullText,
                            targetText: target,
                            matchedCriterion: matchedCriterion
                        )
                    } else if manifest.promptVersion == "curated_evidence_profile_v4" {
                        guard let evidenceText = pair.evidenceText,
                              let matchedCriterion = pair.matchedCriterion else {
                            XCTFail("Curated pilot pair must include criterion and evidence.")
                            continue
                        }
                        result = try await service.suggestForCuratedEvidencePilot(
                            targetText: target,
                            evidenceText: evidenceText,
                            matchedCriterion: matchedCriterion
                        )
                    } else if manifest.promptVersion == "evidence_grounded_profile_v3" {
                        result = try await service.suggestForEvidencePilot(
                            sourceText: resume.fullText,
                            targetText: target,
                            jobContext: job.evaluationContext
                        )
                    } else {
                        result = try await service.suggestForPromptPilot(
                            sourceText: resume.fullText,
                            targetText: target,
                            jobContext: job.evaluationContext,
                            temperature: temperature
                        )
                    }
                    let proposedResume = resume.fullText.replacingCharacters(in: range, with: result.proposedText)
                    let evidenceQuoteExact = exactQuotes(result.sourceEvidence, in: resume.fullText)
                    let rawSelectionExact = result.rawProposal.lowercased() == "none"
                        ? false
                        : exactQuotes(result.rawProposal, in: resume.fullText)
                    let criterionExact = result.matchedCriterion.lowercased() == "none"
                        ? result.proposedText == target
                        : containsNormalized(result.matchedCriterion, in: job.evaluationContext)
                    let referenceValidationPassed = result.proposedText == target
                        ? result.matchedCriterion.lowercased() == "none"
                        : rawSelectionExact && evidenceQuoteExact && criterionExact
                            && result.rawProposal == result.sourceEvidence
                            && result.proposedText == result.sourceEvidence
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        selectionReason: pair.selectionReason,
                        sourceResume: resume.fullText, originalResume: resume.fullText,
                        originalText: target, jobPosting: job.fullText,
                        jobContext: job.evaluationContext,
                        promptVersion: manifest.promptVersion, temperature: temperature,
                        rawProposal: result.rawProposal, proposedText: result.proposedText,
                        rationale: result.rationale,
                        matchedCriterion: result.matchedCriterion, sourceEvidence: result.sourceEvidence,
                        guardOutcome: result.guardOutcome.rawValue, proposedResume: proposedResume,
                        evidenceQuoteExact: evidenceQuoteExact,
                        rawSelectionExact: rawSelectionExact,
                        criterionExact: criterionExact,
                        referenceValidationPassed: referenceValidationPassed,
                        error: nil
                    ))
                } catch {
                    records.append(Record(
                        resumeID: resume.id, resumeName: resume.name,
                        jobID: job.id, company: job.company, title: job.title,
                        selectionReason: pair.selectionReason,
                        sourceResume: resume.fullText, originalResume: resume.fullText,
                        originalText: target, jobPosting: job.fullText,
                        jobContext: job.evaluationContext,
                        promptVersion: manifest.promptVersion, temperature: temperature,
                        rawProposal: target, proposedText: target, rationale: "", matchedCriterion: "none",
                        sourceEvidence: "none", guardOutcome: "generation_error",
                        proposedResume: resume.fullText, evidenceQuoteExact: false,
                        rawSelectionExact: false, criterionExact: false,
                        referenceValidationPassed: false, error: String(describing: error)
                    ))
                }
            }
        }
        let sha = { (data: Data) -> String in
            #if canImport(CryptoKit)
            importCryptoHash(data)
            #else
            "unavailable"
            #endif
        }
        let run = Run(
            schemaVersion: 1, study: manifest.study,
            promptVersion: manifest.promptVersion, selectionMethod: manifest.selectionMethod,
            sourceRevision: env["RESUMETUNE_PILOT_REVISION"] ?? "unknown",
            sourceState: env["RESUMETUNE_PILOT_SOURCE_STATE"] ?? "unknown",
            serviceSHA256: env["RESUMETUNE_PILOT_SERVICE_SHA256"] ?? "unknown",
            manifestSHA256: sha(manifestBytes),
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            provider: service.providerDescription, startedAt: startedAt,
            completedAt: formatter.string(from: Date()), records: records
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(run).write(to: outputURL, options: .atomic)
        XCTAssertEqual(records.count, manifest.pairs.count * temperatures.count)
        XCTAssertEqual(records.filter { $0.error != nil }.count, 0, "Failed generations are retained in the run file.")
    }

    private func exactQuotes(_ text: String, in source: String) -> Bool {
        if text.lowercased() == "none" { return true }
        guard let sourceText = normalized(source) else { return false }
        let quotes = text.split(whereSeparator: \.isNewline).map(String.init)
        return !quotes.isEmpty && quotes.allSatisfy { quote in
            guard let quoteText = normalized(quote) else { return false }
            return sourceText.contains(quoteText)
        }
    }

    private func normalized(_ text: String) -> String? {
        let value = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return value.isEmpty ? nil : value
    }

    private func containsNormalized(_ needle: String, in haystack: String) -> Bool {
        guard let needle = normalized(needle), let haystack = normalized(haystack) else { return false }
        return haystack.contains(needle)
    }
}

#if canImport(CryptoKit)
import CryptoKit
private func importCryptoHash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
#endif
