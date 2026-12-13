# Evidence-ID Pilot v2

## Question

Can the on-device model choose relevant source evidence by ID while code preserves the exact source wording?

This was an exploratory study with synthetic resumes and job postings. It is not a real ATS, hiring, or resume-quality result.

## Generation

- The run contains 10 selected resume-job pairs.
- Apple on-device model temperature was `0.0`.
- There were 0 generation errors.
- All 10 returned valid, non-empty IDs from the supplied candidate lists.
- All 10 selected contexts and quotes passed exact-substring checks against the source resumes.
- All 10 proposed profile variants differed from the source profile.
- The model returned IDs only. Code assembled the proposed text from the candidate catalog.
- The candidate catalog was prepared before inference. This pilot does not test automatic extraction of evidence candidates from a resume.
- No separate semantic factuality audit was completed. Exact source matching is the only completed support check.

The raw run and its provenance are in `generation-run.json`.

## Blinded whole-resume ratings

The ATS-style packets contained four records per pair: original, selected text, a repeat of the selected text, and a duplicate of the original. The conditions were randomized and hidden. A fresh Luna evaluator received one batch per resume.

Nine of ten batches have ratings. In each completed batch, all four records received the same score. Thus, the selected resume delta was zero for 9 of 9 completed pairs, and the duplicate baseline agreed for 9 of 9. These are partial results. One evaluator declined the requested per-profile ATS scoring, so 4 ratings are missing. Do not fill them with assumed values or treat the partial result as a 10-pair summary.

The unchanged scores are not evidence that the profile variants have no effect. The selected evidence remained elsewhere in each full resume, and the 1–5 whole-resume measure may not respond to a change in placement. The evaluator refusal is recorded in `EVALUATOR-REFUSALS.md`.

## Profile evidence diagnostic

A second diagnostic asked whether the short profile passage explicitly covered criteria in its job context. It avoids an overall score and requests evidence quotes. Three batches were attempted; two replies were saved and one evaluator declined. This is incomplete. Do not calculate or report an aggregate coverage change from these replies.

## Guard and provenance meanings

The production `ClaimGuard` compares ordered tokens in the source passage and proposal. It blocks any token change. It is not a truth checker.

The v2 pilot did not use `ClaimGuard` to accept its constructed text. A separate source-provenance check confirmed that the returned IDs existed in the candidate catalog and that each selected context and quote occurred exactly in the source resume. This proves text provenance only. It does not prove meaning, context association, or truth outside the synthetic source.

## Decision

Do not run the full 50-pair version of this design yet. The generation and provenance steps passed, but the outcome measure did not show differences in nine complete pairs and the evaluator protocol had missing data. First define and pilot a more sensitive, explainable profile-level outcome. Keep whole-resume scoring separate if a complete evaluator protocol is available.
