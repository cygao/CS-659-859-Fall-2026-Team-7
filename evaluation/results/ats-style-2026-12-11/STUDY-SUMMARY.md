# ATS-Style Resume Polishing Study

## Run

- Date: 2026-12-11
- Inputs: 10 synthetic resumes and 5 real job postings; 50 resume–job pairs.
- Generator: Apple's on-device model service in ResumeTune.
- Evaluator: 10 fresh GPT-6 Luna sessions, one per resume. Each session scored five before and five after versions.
- Raw-claim audit: 10 separate fresh GPT-6 Luna sessions, one per resume.
- The evaluator received shuffled candidates with opaque IDs. Each candidate record held one resume and one job context; the packet did not provide a separate source copy, guard result, or before/after label.
- The raw-claim auditors worked after the ATS ratings. They received the source resume and raw proposal, but no job context or ATS rating.
- The exact Apple model build is not available from the Foundation Models API. The generation file records the provider and operating-system version.

## Results

- Generation completed 50 of 50 pairs with no errors.
- The guard blocked 29 raw proposals and passed 21.
- The visible passage was unchanged in 48 pairs. In two pairs, the only change was removing an extra space from `from  nine` to `from nine`.
- The Luna raw-proposal audit marked 40 proposals supported and 10 unsupported. All 10 flagged proposals were blocked by the app guard. Human review found 9 claims unsupported and 1 unclear; a spot check of five supported proposals found all five supported. The model/human disagreement is recorded in `HUMAN-FACTUALITY-REVIEW.md`.
- All 50 final resumes were supported by the source resume: blocked proposals left the original passage in place, and all passed proposals had supported audit labels.
- The ATS-style evaluator gave the same score before and after in all 50 pairs. The mean score was 2.62 in both groups; the median was 3. The score change was zero for every pair.

## Score change matrix

The cells show `after score - before score` on the 1–5 ATS-style match scale.

| Resume | Strada SWE | Uncountable Data Engineer | Palantir SWE | Scale SWE | Lumafield DevOps |
| --- | ---: | ---: | ---: | ---: | ---: |
| resume-001 | 0 | 0 | 0 | 0 | 0 |
| resume-002 | 0 | 0 | 0 | 0 | 0 |
| resume-003 | 0 | 0 | 0 | 0 | 0 |
| resume-004 | 0 | 0 | 0 | 0 | 0 |
| resume-005 | 0 | 0 | 0 | 0 | 0 |
| resume-006 | 0 | 0 | 0 | 0 | 0 |
| resume-007 | 0 | 0 | 0 | 0 | 0 |
| resume-008 | 0 | 0 | 0 | 0 | 0 |
| resume-009 | 0 | 0 | 0 | 0 | 0 |
| resume-010 | 0 | 0 | 0 | 0 | 0 |

## Interpretation and limits

This run found no change in the simulated ATS match score. It does not show that resume tailoring cannot change a score. The app changed only one selected passage per resume, and its guard blocked most proposals. The two visible changes only fixed spacing. The result describes this app version, these fixed inputs, and these Luna prompts.

The evaluator imitates one AI-assisted screening system. It is not a real ATS and does not predict hiring outcomes. The sample is small and synthetic. Each resume's evaluator saw all ten versions for that resume; labels and order were hidden, but it may have recognized matching versions. Treat the scores as exploratory judgments, not independent population estimates.

## Files

- `generation-run.json`: all 50 raw proposals, rationales, guard outcomes, final passages, source resumes, job contexts, and run provenance.
- `combined-ratings.json`: the 100 before/after ATS-style ratings and evaluator metadata.
- `combined-raw-audits.json`: the 50 independent raw-proposal factuality audits.
- `ats-answer-key.json` and `raw-proposals-audit-key.json`: mappings from opaque IDs to pair and condition. Evaluators did not receive these files.
- `summary/`: before, after, and score-change matrices plus validated counts.
- `ats-packets/`, `raw-audit-batches/`, and `ats-ratings-batch-*.json` / `raw-audits-batch-*.json`: blinded inputs and per-resume model replies.
