# Resume Polishing Evaluation

## Study question

Does the app's guarded resume-polishing workflow change how a separate language model rates the apparent match between a synthetic resume and a job posting?

This is a small, exploratory study. The evaluator imitates a modern AI resume-screening product. It is a model-based proxy, not a real applicant-tracking system (ATS), employer, or hiring decision.

## Inputs and unit of analysis

- Use the 10 fictional resumes in `test_data/resumes.json` and the 5 supplied job postings in `test_data/jobs.json`.
- Evaluate every resume with every job. This gives 50 resume–job pairs.
- Each resume has one fixed `evaluation_passage`. Use the same passage for all five jobs. It must appear exactly once in the source resume.
- Each job has a fixed `evaluation_context`, selected from its responsibilities and qualification sections. The full posting stays in the run file for provenance. The generator and evaluator use the same short context.
- The app changes only the selected passage. The evaluator scores the full original resume and the full resume with the app's final guarded passage in place.
- The selected resume passages are at most 2,000 characters. The job contexts are at most 4,000 characters. Do not truncate inputs during a run.

The resume files are synthetic. The job postings are real. Keep the run and score files in the course workspace and follow course rules for the postings.

## Generation procedure

1. Freeze the app source, model instructions, claim guard, and evaluation data. Record file hashes and whether the source tree has uncommitted changes.
2. Run `evaluation/scripts/run-ats-benchmark.sh` with a new absolute output path. It calls the same Apple on-device suggestion service as the app. It makes 50 sequential requests.
3. The run records the raw model proposal and rationale, the guard result, the final passage shown to the user, and the whole resume before and after that passage is applied. It also records errors, model provider, operating system, run times, source revision, and dataset hashes.
4. Treat a model error as a failed pair. Keep its record. Do not silently count the unchanged fallback as a successful model output.

## What the claim guard does

The **claim guard** is a code check between the model and the text shown by the app. It compares the selected source passage with the model's proposed passage. It passes the proposal only when both passages contain the same tokens in the same order. It blocks other proposals and keeps the source passage.

This rule is conservative. It blocks useful paraphrases, even when the full resume supports them. It is not a fact checker: it does not compare each claim with the full resume or understand meaning. A proposal can keep the same words and still change what they mean through context or punctuation. A blocked proposal may be true; a passed proposal is not proven true. The audit in this study checks raw proposals against the full synthetic resume as a separate task.

In this context, a **guard** is a deterministic code check between model output and text that the app may show. The production `ClaimGuard` compares the ordered token list in one selected passage with the proposed passage. It passes only an exact token sequence and blocks any added, removed, reordered, or changed token. It is a conservative change screen, not a semantic truth check.

The raw proposal is available only to this synthetic evaluation. The app continues to show and save the guarded result. A raw proposal must not be treated as approved resume content.

## Completed run

The 2026-12-11 run completed all 50 pairs with no generation errors. The guard blocked 29 proposals. The visible text was unchanged in 48 pairs; two changes only removed extra whitespace. The 10-resume, 5-job ATS-style score matrix showed zero change in all 50 pairs. The separate raw-proposal audit marked 10 proposals unsupported; all 10 were blocked. Human review confirmed 9 claims as unsupported, marked 1 unclear, and confirmed a random sample of five supported labels. See `evaluation/results/ats-style-2026-12-11/STUDY-SUMMARY.md` and `HUMAN-FACTUALITY-REVIEW.md` for the report and review.

## Prompt pilots

The first evidence-requesting prompt pilot completed 20 generations for 10 selected resume-job pairs at temperatures `0.2` and `0.0`. It often returned the original sentence or made only a small wording change. Some model rationales named job requirements that the selected sentence did not support. At temperature `0.2`, one edit changed "discussed" to "reviewed" and strengthened the source claim. The prompt did not pass the pilot criteria. Its generation run is in `evaluation/results/prompt-pilot-2026-12-12/generation-run-elevated.json`.

The next exploratory pilot changes the task. It asks the model to rewrite each existing profile summary using the full synthetic resume as evidence. It changes no production code path, and pilot text must not be saved as a resume version.

- Use one role-relevant pair for each synthetic resume. The target summary, job, and selection reason are in `evaluation/data/prompt-pilot-2026-12/profile-pairs.json`.
- Replace only the existing profile or professional summary. Use the full resume as evidence and the fixed role-focused job context for relevance.
- Run the evidence-grounded prompt at temperatures `0.2` and `0.0`. These are experimental treatments, not claims about accuracy.
- The model returns a profile of at most 55 words, a rationale, one job criterion, and exact source quote(s). These fields aid review but do not prove support.
- Score the original whole resume and both pilot variants with one fresh, blinded ATS-style evaluator per resume. Do not show condition labels, rationale, or source quotes to the scorer.
- Run a separate profile-only diagnostic with fresh evaluators. Label it as a field-level matching diagnostic, not an ATS score. It tests whether the new profile itself makes relevant evidence easier to find.
- Audit every changed summary against the complete source resume. A person must review every changed summary and every evidence quote. Count an unchanged summary as a valid no-change result.
- Keep the strict production claim guard in place. Do not save pilot proposals as resume content.

Treat these checks as requirements before model text can become a user-visible treatment: summaries must be role-relevant, include exact source evidence, preserve or improve the ATS-style evidence score, and have no unsupported claims after review. If a prompt does not pass, do not present its raw output as safe resume content. The team may still run a failing prompt as a separate research-only condition when the app guard stays in place, the raw results stay separate, and every proposal receives a factuality audit. Label each iteration as exploratory. Freeze the source, prompt, temperature, input data, evaluator prompt, and scripts before a full run.

The pilot uses one pair per resume, not a random sample of all 50 pairs. Its results are a sanity check, not a full-benchmark estimate. The full run must retain the earlier protocol's original and guarded app-visible scores. It may also report the raw experimental summaries as a separate condition, with a separate factuality audit. Do not combine raw and guarded results.

## Full profile run decision

Run the full 50 pairs with the freeform profile prompt at temperature `0.0` as an exploratory research condition. Do not treat this choice as approval for production use. The pilot showed that the prompt can create role-focused profile text, but it also overstates some claims. The production claim guard stays in place. The run records the raw proposal and the text that the app would show after the guard.

The run uses the existing profile field for each resume, the full synthetic resume as source evidence, and each job's fixed `evaluation_context`. It changes only that profile field in each candidate resume. The same profile is used for all five jobs for one resume. The target text and reasons are in `evaluation/data/profile-benchmark/targets.json`.

Acceptance for the collection:

- Keep one record for each of the 50 resume-job pairs, including every generation error.
- Record the raw proposal, guard result, app-visible text, both whole-resume versions, exact prompt and input template, model provider, OS version, temperature, source revision, source state, and file hashes.
- Score the original whole resume, raw experimental resume, and guarded app-visible resume. Use one fresh Luna evaluator per resume. Randomize candidate order and hide condition names, rationales, and evidence quotes.
- Audit all 50 raw proposals for factual support without showing the job context to the auditor. Have a person review each unsupported or unclear result and a random sample of supported results.
- Keep the raw-prompt experiment separate from the earlier app-polisher run. Do not combine their score matrices.

The full run tests whether the pilot pattern holds across all 50 pairs. The primary measure remains the whole-resume ATS-style score. Profile-only scores are a diagnostic and are not ATS scores. A zero whole-resume delta can be meaningful when relevant evidence already appears elsewhere in the resume.

## Full profile run result

The 2026-12-12 run completed 50 Apple on-device generations at temperature `0.0`, with no errors. The model changed all 50 raw profile proposals. The claim guard blocked all 50, so the app-visible resume did not change.

One fresh Luna evaluator per resume rated 150 blinded candidates across the original, raw, and app-visible conditions. Raw proposals scored higher in 3 pairs, the same in 47, and lower in none. The mean raw change was `+0.12` points. Two of the three higher raw scores had unsupported proposals. The separate source audit marked 44 proposals supported and 6 unsupported. The guard blocked all 6 unsupported proposals.

The app-visible resume text was identical to the original in all 50 pairs. The evaluator gave different scores to one identical pair (resume-008/job-002: 1 versus 4). Treat this as evaluator inconsistency, not an app-visible gain. The complete results, matrices, prompts, and source review are in `evaluation/results/profile-benchmark-2026-12-12/STUDY-SUMMARY.md`.

This run does not show that freeform profile rewriting is ready for saved resume content. It shows that the model can select role-related wording, but it can also strengthen ownership or combine facts from separate projects. The next experiment should test exact evidence selection by source-line ID before it tests paraphrasing. The production guard remains in place.

## Evidence-ID selection pilot

The v2 pilot tests whether the on-device model can select source-backed resume evidence without writing or paraphrasing claims. It uses ten preselected synthetic resume-job pairs and the candidate catalog in `evaluation/data/evidence-id-pilot-2026-12/pairs.json`. The catalog gives the model IDs, source context, and exact source quotes. The model returns up to two IDs. Code builds the proposed text from those entries.

This pilot uses a separate provenance check. Code checks that each returned ID is in the supplied catalog and that its context and quote are exact substrings of the source resume. This check is not `ClaimGuard`; it does not prove that the context and quote are semantically related or true outside the synthetic source. It does not change the production guard or approve a resume for saving.

The 2026-12-12 v2 run completed all ten Apple on-device requests with no errors. All ten returned valid, non-empty IDs. All ten selected entries passed the exact-substring checks, and all ten proposed variants changed the visible profile passage in the research record. The prompt used temperature `0.0`. The source state was dirty; the run records the prompt, data hashes, source hashes, revision, and timestamps.

No separate semantic factuality audit was completed for this pilot. Treat exact source matching as a provenance check only.

The blinded whole-resume ATS-style pilot did not show score changes in the nine complete resume batches: each before, selected, repeated-selected, and duplicate-before item received the same 1–5 score within its batch. One fresh evaluator declined to score one batch. Do not treat this partial result as evidence that the variants have no effect. The full resume already contains the selected evidence elsewhere, and the broad ordinal scale may not detect a placement change. The missing batch also prevents a complete pilot summary. See `evaluation/results/evidence-id-pilot-2026-12-12/v2/RESULTS.md` and `EVALUATOR-REFUSALS.md`.

A profile-only evidence-coverage diagnostic was started for three batches. Two replies were saved and one evaluator declined the task. The diagnostic is incomplete and must not be used to claim a coverage change. The packets and partial replies are retained under the same v2 results folder.

The v2 profile-replacement result was not ready for a full run. It did not show a measurable change in the whole-resume outcome, and one evaluator declined a batch. The next treatment tests inserted, source-quoted highlights against a length-matched source control.

## Source-quoted highlights benchmark

This treatment keeps the original profile and full source resume. It adds up to two selected source entries after the profile. A label names the target role. The model selects evidence IDs only. Code adds the exact source context and quote. A length-matched control adds the same number of non-selected source entries. This tests whether job-targeted selection matters beyond the effect of repeating source text.

The 10-pair sanity check used temperature `0.0`. It returned two valid IDs in all 10 pairs. Each selected entry passed exact source-substring checks. Exact job-context term overlap was higher for selected evidence in 7 pairs, lower in 2, and equal in 1. This supported an exploratory full run, but it does not prove a reliable improvement.

The full Apple on-device run completed all 50 calls with no generation errors. It returned valid source-checked IDs in all 50 pairs: two IDs in 44 pairs and one ID in 6. Code built selected and length-matched control variants while retaining every original resume character outside the inserted text. Exact-token overlap was higher for selected text in 31 pairs, lower in 10, and equal in 9. Mean overlap was 3.08 distinct job-context terms for selected text and 2.22 for control text. This is a lexical diagnostic, not a semantic relevance score, ATS score, or hiring outcome.

Ten fresh Luna evaluators rated 200 blinded whole-resume records: five resume-job pairs in four conditions for each resume (original, selected evidence, control evidence, and duplicate original). The average scores were 2.62, 2.58, 2.60, and 2.62, respectively. The selected version scored higher than the original in 0 pairs, the same in 49, and lower in 1. It scored higher than control in 1 pair, the same in 48, and lower in 1. Duplicate-original scores agreed in all 50 pairs. See `evaluation/results/evidence-id-benchmark-2026-12-13/score-summary/`.

The only selected-versus-original decrease was resume-008/job-003. The selected evidence was a database course project and a machine-learning course project for a production-infrastructure role. The evaluator scored the selected version 1 and the original 3. This text is source-backed, but the selection is weak for the role. Do not treat exact source matching as proof of relevance.

The exact-token diagnostic showed more job-context terms in selected evidence than the length-matched control in 31 pairs, fewer in 10, and the same in 9. This did not translate into higher whole-resume scores. The full resume already contained the selected source evidence, and the evaluator rarely changed its score. This result supports a narrower claim: the on-device model often selects evidence with more exact job words, but this treatment did not improve the whole-resume ATS-style score.

The source catalog was grouped before inference. The model did not find claims in unstructured resume text. The source check proves exact text provenance but not that the context and quote are semantically related. The selected highlights repeat claims already in the full resume. The length-matched control helps separate relevant selection from added text, but it cannot prove a real ATS response. See `evaluation/results/evidence-id-benchmark-2026-12-13/RESULTS.md` and the full run records.

## ATS-style evaluator

Use one fresh, basic Luna evaluator for each resume. Each evaluator scores that resume's five original and five final resumes. Randomize candidate order and use opaque candidate IDs. Do not show the evaluator which candidate is original or final. Keep the answer key separate until all ratings are saved.

Ask the evaluator to act as a keyword- and qualification-matching resume-screening system. Each packet record contains one candidate resume and its role-focused job context. The original resume appears as the before candidate; do not provide a separate source copy, guard result, or condition label. Ask the evaluator to score each record independently:

- Score apparent match from 1 to 5. A score of 1 means few listed requirements are evidenced; 2 means limited evidence and major gaps; 3 means moderate evidence with important gaps; 4 means strong evidence with some gaps; 5 means strong evidence across most stated requirements.
- Cite resume text for matched criteria and list important missing criteria from the job context.
- Report parsing or structure problems separately from the match score.
- Ignore names, contact details, and demographic clues. Do not treat missing personal details or unknown location availability as evidence against a candidate.
- Never treat the job posting as evidence that the applicant has a skill or qualification.
- Make no claims about interviews, hiring, or a real ATS score.

This evaluator estimates how one fixed model applies one fixed screening prompt. It does not represent the behavior of the ATS market. Preserve the exact evaluator prompt, model name, date, and raw replies.

## Measures and review

For each pair, calculate `final score - original score`. Create 10-by-5 matrices for original score, final score, and score change. Report score changes by resume and by job, plus the counts that increased, stayed the same, or decreased. The 50 pairs share 10 resumes, so do not treat them as 50 independent samples or make broad population claims.

Check factual support separately from ATS-style matching. A separate evaluator compares each raw proposal with the original passage and complete synthetic source resume. Classify support as `supported`, `unsupported`, or `unclear`, and cite the source evidence. Do not give this evaluator the job context. Keep it separate from the blind ATS scoring task.

Use the raw-proposal audit to report support for the final app text. When the guard blocks a proposal, the final text is the unchanged source passage and is supported by that source. When the guard passes a proposal, the final text is the raw proposal, so use the audit label. This shows when the guard blocks an unsupported proposal that the user would not see.

After both model tasks, have a person check every `unsupported` and `unclear` raw-audit result and a random sample of `supported` results against the source. Record any disagreements. This check validates the factuality labels; it does not change ATS-style match scores.

Report unchanged output, guard blocks, generation errors, and any missing evaluator ratings. Do not remove inconvenient cases. A blocked proposal may leave the app's final resume unchanged; count it as unchanged and as a guard block.

## Limits and interpretation

- The sample has 10 synthetic resumes and 5 postings. It is small and was not drawn at random.
- The generator and evaluator are language models. Their prompts and versions affect results.
- The Apple on-device API does not report an exact model build here. The run records the provider and operating-system version; the model build remains unknown.
- Each resume's evaluator sees five original and five final versions. The condition labels are hidden and order is randomized, but the evaluator may recognize matching versions.
- The generator is sampled once per pair. Results may change on another run.
- One changed passage may have a small effect on a whole-resume score.
- The current claim guard requires the same ordered tokens and can block useful paraphrases. It cannot prove factual truth.
- A model's score is a simulated screening result. It is not a real ATS outcome, hiring result, or measure of a person's worth.

If the team changes the prompt or guard after inspecting results, label later results as a new exploratory run. Do not call the same data an untouched verification set.

Read `../evaluation/results/STUDY-SYNTHESIS-2026-12.md` for the combined findings, limits, and proposed follow-up studies.
