# Evidence-ID Highlight Benchmark

## Study question

Does selecting existing evidence for a job add more job-context terms near the profile than adding a length-matched set of other source evidence?

This is an exploratory study with synthetic resumes. The result is not a real ATS score or a hiring outcome.

## Frozen procedure

- Use 10 synthetic resumes and 5 supplied job postings for 50 pairs.
- The Apple on-device model selects up to two evidence IDs at temperature `0.0`.
- The catalog contains source contexts and exact source quotes. Code does not let the model write or paraphrase text.
- Code adds a short selected-evidence block after the unchanged profile. It keeps the complete original resume. This makes a job-specific variant and preserves the master content.
- For each pair, code also adds a control block with the same number of non-selected source items. It chooses items with similar character counts. This controls for added text length and duplication.
- The whole-resume rating conditions are original, selected evidence, control evidence, and duplicate original. The ATS packets hide these labels and randomize the records.

## Generation and source checks

- Apple on-device calls: 50.
- Generation errors: 0.
- Valid selected IDs: 50/50.
- Pairs with two selected IDs: 44/50; one ID: 6/50.
- Source-provenance checks: 50/50 passed.
- Source preservation checks: all 50 targeted and all 50 control variants retain the original resume unchanged outside the inserted block.

The first collection attempt wrote all 50 records, then returned a test failure because its final count assertion still expected 10. The assertion is now based on the configured expected pair count. The saved run has 50 records and no generation errors. The variant builder independently checked the 50-pair run and source preservation.

## Exact-token diagnostic

The script counts distinct non-stop words shared by the selected text and the job context. It reports exact-token overlap only. It does not detect synonyms, meaning, experience level, or job fit.

- Selected evidence had more matching terms than the length-matched control in 31 pairs.
- The control had more in 10 pairs.
- The conditions tied in 9 pairs.
- Mean matching terms: 3.08 for selected evidence and 2.22 for control evidence.
- Mean term coverage: 4.10% for selected evidence and 2.47% for control evidence.

This suggests that the selector often chooses text with more exact job words than a length-matched random source choice. The result is mixed. It does not prove that the selected text is more semantically relevant or that a real ATS would score it higher.

## Blinded whole-resume ratings

Ten fresh Luna evaluators each rated 20 blinded records. All 200 ratings passed ID, field, and score-range checks. The score matrix is in `score-summary/score-matrix.csv`; the validated replies are in `score-summary/combined-ratings.json`.

- Mean score: original `2.62`, selected `2.58`, control `2.60`, duplicate original `2.62`.
- Selected versus original: 0 higher, 49 unchanged, 1 lower.
- Selected versus control: 1 higher, 48 unchanged, 1 lower.
- Duplicate-original scores agreed in all 50 pairs.

The only selected-versus-original decrease was `resume-008/job-003`: the score changed from 3 to 1. The selected highlights were a database course project and a machine-learning course project for a production-infrastructure role. The evaluator said that they did not show production platform or infrastructure work. The text is source-backed, but the selection is weak for this role. This is a useful example of the difference between exact provenance and good job relevance.

The exact-token diagnostic favored selected evidence in 31 pairs, but the whole-resume evaluator almost always gave the same score. The evidence already appears elsewhere in the full resume, and the evaluator does not seem to reward repetition or placement. The method increased lexical overlap, but it did not improve the 1–5 whole-resume measure.

## Limits

The evidence catalog was prepared before inference and contains manually grouped source contexts and quotes. The model selected from this list; it did not find evidence in an unstructured resume. The source check proves that each context and quote occurs in the source. It does not prove the association or meaning. The new highlights repeat evidence already present in the resume. A score increase may reflect repetition or position. The matched-length control helps test repetition, but it is not a human reading test.

The production `ClaimGuard` was not used to approve this research variant. It checks token identity in one passage and does not prove truth. The evidence-ID path uses a different source-provenance check and is not production behavior.

The collection test initially failed after it wrote all 50 results. A final test assertion still expected 10 results. The saved run contains all 50 pairs and no generation errors. The assertion now uses the configured expected pair count. The fixed test builds and skips when no opt-in input is set. The independent variant builder checked all 50 source selections and outputs. The generation file records the test hash used during collection.
