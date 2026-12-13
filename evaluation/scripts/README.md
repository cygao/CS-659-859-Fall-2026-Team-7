# Evaluation Scripts

Put scripts for dataset preparation and scoring here. Scripts must keep development and verification data separate. Use fixed inputs and record the script version for each run.

Do not send real applicant data to a model. Do not add credentials or model weights to the repository. Document each script's inputs and outputs before the team uses it.

## Factual preservation collection

`run-factual-preservation.sh` collects responses from the app's Apple on-device service. It uses fixed synthetic cases in `evaluation/data/factual-preservation/`. It writes one JSON file to the path you give it. The path must be absolute and must not already exist.

```sh
./evaluation/scripts/run-factual-preservation.sh development /private/tmp/resumetune-dev-run.json
./evaluation/scripts/run-factual-preservation.sh verification /private/tmp/resumetune-verification-run.json
```

Use the development set for prompt and guard changes. Freeze those changes before you use the verification set. Do not tune against verification examples. The collection is separate from the proposed course experiment. It is not an ATS or hiring outcome evaluation.

The file records each source, job text, returned suggestion, rationale, guard outcome, and model error. It also records the dataset hash, source revision, source state, operating system, and run time. A blocked model proposal is replaced by the original text. The raw blocked proposal is not recorded. The check does not establish that an unblocked suggestion is factual.

Review each case against its `review` question. Record supported, unsupported, unchanged, and error outcomes with short reasons. A failed collection test can still leave a result file with the individual errors. Report the number of cases, guard blocks, errors, and human findings. Do not label all returned outputs as correct without review.

## 50-pair ATS-style evaluation

The course evaluation uses 10 synthetic resumes and 5 job postings. First run the app's Apple on-device model for all 50 resume and job pairs:

```sh
./evaluation/scripts/run-ats-benchmark.sh /private/tmp/resumetune-ats-run.json
```

This command performs real on-device inference. It is not a dry run. It writes one generation record for each pair. Each record includes `resumeID`, `jobID`, `sourceResume`, `jobPosting`, `jobContext`, `originalText`, `originalResume`, `finalResume`, `rawProposal`, `rawRationale`, `finalText`, `rationale`, `guardOutcome`, and `error`. `rawRationale` is the model's explanation before the guard; `rationale` is the explanation shown with the final guarded result. Run-level provenance includes dataset hashes, `generationProtocolVersion`, `suggestionServiceSHA256`, `claimGuardSHA256`, `collectionTestSHA256`, `collectionScriptSHA256`, source revision and state, operating system, provider, and timestamps. `originalResume` and `finalResume` are the whole resume before and after the app applies its guarded passage. The ATS scorer rates those whole resumes against the same curated, role-focused `jobContext` used by the polisher. The full `jobPosting` stays in the run as provenance and is not sent to the evaluator.

Prepare blinded packets after the on-device generator run:

```sh
python3 evaluation/scripts/prepare-ats-ratings.py \
  /absolute/path/to/generation-run.json \
  /absolute/path/to/ats-packets \
  /absolute/path/to/ats-answer-key.json
```

The script checks the 10-by-5 design and writes 10 randomized, per-resume batches with before and after candidates. Each ATS record contains only an opaque candidate ID, status, candidate resume, and `jobContext`. The packet does not include a separate source resume, raw proposal, factual-support label, or before/after condition. It removes the first resume line and common contact identifiers from the candidate text. Keep the answer key private until all ratings are complete. Give each batch to one fresh evaluator. Do not give the evaluator the key. The evaluator prompt is included in every batch. It asks for a 1–5 apparent ATS match score, evidence, missing criteria, and parsing concerns. It does not ask for a factuality judgment or measure a real ATS or hiring outcomes.

The script also writes `raw-proposals-audit.json` and `raw-proposals-audit-key.json` beside the packet folder. The raw audit file has 10 per-resume batches and one opaque record for each of the 50 raw proposals. It includes the source resume, original passage, and raw proposal. It does not include job, company, or guard status. It does not add raw proposals or source text to the ATS packets. Keep the raw-audit key private. After all ATS ratings are complete and saved, give each raw-audit batch to a fresh evaluator session that did not score the ATS packets. The raw auditor must only judge whether each claim is supported by the source resume. Do not use the raw audit result to change an ATS score. The raw prompt is included in the file.

For a prompt experiment with three conditions, pass `--include-raw` when preparing the ATS packets. This adds the raw proposal and the guarded app-visible resume beside the before resume. The answer key then has 150 candidates. The raw text is a research condition. It is not approved resume content. Keep its score matrix separate from the app-visible score matrix.

Combine ATS evaluator replies in one JSON file with a top-level `ratings` array. Each rating must use the packet's `candidateID`, an integer `matchScore` from 1 to 5, `matchReason`, `evidenceSnippets`, `missingCriteria`, and `parsingConcerns`. Omit ratings only for entries marked `generation_error`.

Combine raw-auditor replies in another JSON file with a top-level `audits` array. Each audit must use `auditID`, `factualSupport` (`supported`, `unsupported`, or `unclear`), `factualEvidence`, and `unsupportedClaims`. Omit an audit only when the raw-proposal record is marked `generation_error`.

Validate the ratings and make the matrices:

```sh
python3 evaluation/scripts/summarize-ats-ratings.py \
  /absolute/path/to/generation-run.json \
  /absolute/path/to/ats-answer-key.json \
  /absolute/path/to/combined-ratings.json \
  /absolute/path/to/raw-proposals-audit-key.json \
  /absolute/path/to/combined-raw-audits.json \
  /absolute/path/to/ats-summary
```

The output folder must not exist. It contains before, after, and after-minus-before CSV matrices. `summary.json` derives final-resume factual support from the separate raw-proposal audit and guard outcome: the before resume is the source; a blocked proposal leaves the source unchanged; a passed proposal must match the visible final passage and uses the raw-audit label. It reports these derived final-resume counts separately from raw-proposal counts by guard status. It also reports unchanged output, guard blocks, and generation errors. A blank matrix cell means generation failed and the after version could not be scored. Have a person check every unsupported or unclear raw-audit label and a random sample of supported labels. Record any disagreements without changing ATS-style match scores. Treat scores as the judgment of the named evaluator model and prompt. Keep the prompts, model names, date, source revision, and all raw evaluator replies with the study record. Do not describe the scores as ATS results or hiring predictions.

For the three-condition profile benchmark, save each fresh evaluator reply as `ratings/resume-NNN.json` and use the profile benchmark summarizer after all ten replies are present:

```sh
python3 evaluation/scripts/summarize-profile-benchmark.py \
  evaluation/results/profile-benchmark-2026-12-12/generation-run.json \
  evaluation/results/profile-benchmark-2026-12-12/ats-answer-key.json \
  evaluation/results/profile-benchmark-2026-12-12/ratings \
  evaluation/results/profile-benchmark-2026-12-12/score-matrices
```

The output folder must not exist. The script checks all 150 candidate IDs and writes one score matrix per condition, two delta matrices, and `summary.json`. It does not audit factual support. Keep the raw-proposal factuality review as a separate task.

Save each separate raw auditor reply as `audits/resume-NNN.json`. After all ten replies are present, validate and combine them:

```sh
python3 evaluation/scripts/summarize-profile-audits.py \
  evaluation/results/profile-benchmark-2026-12-12/generation-run.json \
  evaluation/results/profile-benchmark-2026-12-12/raw-proposals-audit-key.json \
  evaluation/results/profile-benchmark-2026-12-12/audits \
  evaluation/results/profile-benchmark-2026-12-12/audit-summary
```

The output folder must not exist. The script checks all 50 audit IDs, then writes `combined-raw-audits.json` and `summary.json`. A person must review each unsupported or unclear label and a random sample of supported labels. Keep that review in a separate report.

## Evidence-ID selection pilot

This pilot asks the on-device model to choose source evidence by ID. The model does not write resume text. Code builds the selected text from the fixed candidate catalog. The pilot uses 10 preselected resume-job pairs:

```sh
./evaluation/scripts/run-evidence-id-pilot.sh \
  "$PWD/evaluation/results/evidence-id-pilot-2026-12-12/generation-run.json"
```

The output path must be absolute, new, and inside an existing folder. The script records every selected ID, candidate, proposed text, app-visible text, source validation result, prompt, data hashes, source hashes, source revision, source state, model provider, temperature, and timestamps. The pilot uses a separate provenance check. It checks that each selected ID is in the candidate list and that its context and quote occur exactly in the source resume. It does not use `ClaimGuard`, and it does not prove that the context and quote are semantically related or true outside the source.

Prepare blinded whole-resume rating packets and source-audit packets:

```sh
python3 evaluation/scripts/prepare-evidence-id-pilot.py \
  /absolute/path/to/generation-run.json \
  /absolute/path/to/ats-packets \
  /absolute/path/to/ats-answer-key.json \
  /absolute/path/to/audit-packets \
  /absolute/path/to/audit-answer-key.json
```

The ATS packet has four records for each pair: the original resume, the selected variant, a repeat of the selected variant, and a duplicate of the original. It hides the condition labels and uses opaque IDs. Use one fresh evaluator for each resume. Do not give evaluators an answer key, generation run, or audit packet. The repeat records estimate whether the evaluator gives the same score to identical text. Keep every reply. A refusal or missing rating is missing data; do not estimate it.

Save each evaluator reply as `ratings/resume-NNN.json`. A complete pilot needs 40 ratings and 10 source audits. Then run:

```sh
python3 evaluation/scripts/summarize-evidence-id-pilot.py \
  /absolute/path/to/generation-run.json \
  /absolute/path/to/ats-answer-key.json \
  /absolute/path/to/ratings \
  /absolute/path/to/audit-answer-key.json \
  /absolute/path/to/audits \
  /absolute/path/to/summary
```

The output folder must be new. The summarizer checks each ID and score, then writes a score matrix, combined evaluator replies, and a summary. The summary is exploratory. It does not represent an ATS or hiring result.

The 2026-12-12 v2 profile-replacement run produced 10 source-validated variants. Nine complete whole-resume rating batches showed no score change. One evaluator declined a batch, so that pilot is incomplete. A separate profile-evidence diagnostic was also incomplete. See `evaluation/results/evidence-id-pilot-2026-12-12/v2/RESULTS.md`. The later highlight treatment below tests a different change and has its own full-run record.

The profile-evidence diagnostic packets can be rebuilt with:

```sh
python3 evaluation/scripts/prepare-profile-evidence-pilot.py \
  evaluation/results/evidence-id-pilot-2026-12-12/v2/generation-run.json \
  /absolute/path/to/profile-coverage-packets \
  /absolute/path/to/profile-coverage-answer-key.json
```

The diagnostic asks for explicit evidence labels and quotes, not an overall score. The 2026-12-12 diagnostic stopped after three of ten batches because an evaluator declined the task. Its two saved replies are incomplete data. Do not report an aggregate from them.

## Full evidence-ID highlight benchmark

The next treatment keeps the original profile and full resume, then adds up to two source-quoted highlights after the profile. A deterministic control adds the same number of non-selected source items with similar character counts. This tests whether role-selected evidence changes whole-resume ratings beyond the effect of adding repeated text.

Prepare the full 10-by-5 input from the fixed source catalog:

```sh
python3 evaluation/scripts/prepare-evidence-id-benchmark-data.py \
  test_data/resumes.json test_data/jobs.json \
  evaluation/data/evidence-id-pilot-2026-12/pairs.json \
  evaluation/data/evidence-id-benchmark-2026-12/pairs.json
```

Run the Apple on-device selector:

```sh
./evaluation/scripts/run-evidence-id-benchmark.sh \
  "$PWD/evaluation/results/evidence-id-benchmark-2026-12-13/generation-run.json"
```

Build source-preserving variants and the exact-token diagnostic:

```sh
python3 evaluation/scripts/build-evidence-id-variants.py \
  evaluation/results/evidence-id-benchmark-2026-12-13/generation-run.json \
  evaluation/results/evidence-id-benchmark-2026-12-13/variants.json \
  evaluation/results/evidence-id-benchmark-2026-12-13/keyword-diagnostic.csv
```

The builder checks that selected IDs are valid, inserts only exact catalog text, and confirms that the rest of the original resume stays unchanged. It creates a length-matched control from other source evidence. The keyword diagnostic counts exact term overlap only. It is not an ATS score or semantic relevance judgment.

Prepare blinded whole-resume rating packets:

```sh
python3 evaluation/scripts/prepare-evidence-id-benchmark-ratings.py \
  evaluation/results/evidence-id-benchmark-2026-12-13/variants.json \
  evaluation/results/evidence-id-benchmark-2026-12-13/ats-packets \
  evaluation/results/evidence-id-benchmark-2026-12-13/ats-answer-key.json
```

This creates 10 per-resume batches with 20 candidate records each: five pairs in four conditions (original, selected, control, and duplicate original). Use one fresh evaluator per resume. Do not provide the key or variant file. Save each reply to `ratings/resume-NNN.json`. A complete rating run has 200 scores. If an evaluator refuses or omits scores, keep the missing data and report it.

Summarize a complete rating run:

```sh
python3 evaluation/scripts/summarize-evidence-id-benchmark.py \
  evaluation/results/evidence-id-benchmark-2026-12-13/variants.json \
  evaluation/results/evidence-id-benchmark-2026-12-13/ats-answer-key.json \
  evaluation/results/evidence-id-benchmark-2026-12-13/ratings \
  evaluation/results/evidence-id-benchmark-2026-12-13/score-summary
```

The v2 full run completed 50 generations and 200 blinded ratings. The exact-token diagnostic favored selected text over the length-matched control in 31 pairs, the control in 10, and tied in 9. Whole-resume ratings favored the selected version over the original in 0 pairs, tied in 49, and were lower in 1. See `evaluation/results/evidence-id-benchmark-2026-12-13/RESULTS.md`. These are model-based research results, not evidence that a real ATS would score the variants higher.
