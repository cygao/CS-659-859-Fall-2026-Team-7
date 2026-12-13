import Foundation
import XCTest
@testable import FieldnoteCore

/// Opt-in data collection. A human must review the resulting revisions.
final class SyntheticModelEvaluationTests: XCTestCase {
    private struct Dataset: Decodable {
        let version: String
        let split: String
        let cases: [Case]
    }

    private struct Case: Codable {
        let id: String
        let category: String
        let source: String
        let job: String
        let review: String
    }

    private struct Record: Encodable {
        let input: Case
        let proposedText: String?
        let rationale: String?
        let outcome: String
        let error: String?
    }

    private struct Run: Encodable {
        let datasetVersion: String
        let split: String
        let datasetSHA256: String
        let sourceRevision: String
        let sourceState: String
        let systemVersion: String
        let provider: String
        let startedAt: String
        let completedAt: String
        let records: [Record]
    }

    @MainActor
    func testCollectSyntheticModelOutputs() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let inputPath = environment["RESUMETUNE_EVAL_INPUT"],
              let outputPath = environment["RESUMETUNE_EVAL_OUTPUT"] else {
            throw XCTSkip("Opt-in only; use evaluation/scripts/run-factual-preservation.sh.")
        }
        let inputURL = URL(fileURLWithPath: inputPath)
        let outputURL = URL(fileURLWithPath: outputPath)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            XCTFail("Evaluation output exists; choose a new output file.")
            return
        }
        let dataset = try JSONDecoder().decode(Dataset.self, from: Data(contentsOf: inputURL))
        let service = AppleResumeSuggestionService()
        let clock = ISO8601DateFormatter()
        let started = clock.string(from: Date())
        var records: [Record] = []
        for item in dataset.cases {
            do {
                let output = try await service.suggest(sourceText: item.source, jobContext: item.job)
                records.append(Record(input: item, proposedText: output.proposedText,
                                      rationale: output.rationale,
                                      outcome: String(describing: output.guardOutcome), error: nil))
            } catch {
                records.append(Record(input: item, proposedText: nil, rationale: nil,
                                      outcome: "error", error: String(describing: error)))
            }
        }
        let run = Run(datasetVersion: dataset.version, split: dataset.split,
                      datasetSHA256: environment["RESUMETUNE_EVAL_SHA256"] ?? "unknown",
                      sourceRevision: environment["RESUMETUNE_EVAL_REVISION"] ?? "unknown",
                      sourceState: environment["RESUMETUNE_EVAL_SOURCE_STATE"] ?? "unknown",
                      systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                      provider: service.providerDescription, startedAt: started,
                      completedAt: clock.string(from: Date()), records: records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(run).write(to: outputURL, options: .atomic)
        let errors = records.filter { $0.error != nil }.count
        print("Synthetic factual-preservation collection: \(dataset.split), \(records.count) cases, \(errors) errors. Output: \(outputURL.path)")
        XCTAssertEqual(errors, 0, "Inspect the output file for model errors. This test does not assess factual support.")
    }
}
