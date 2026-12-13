# Full Profile Benchmark

## Study question

This study tests whether an Apple on-device model can tailor a short resume profile to a job posting. It also tests whether the proposed text changes a separate model's rating of the full resume. All resumes are synthetic. The job postings are real.

This is an exploratory class study. It does not measure a real applicant tracking system, an interview result, or a hiring decision.

## Method

- The model received the full resume, the profile to replace, and a fixed job criteria excerpt.
- It generated one profile proposal for each of 10 resumes and 5 jobs: 50 pairs total.
- The prompt asked for a profile of up to 55 words. It told the model to use only resume facts and keep contribution level and experience type.
- Generation used the Apple on-device model at temperature `0.0`. It completed 50 requests with no errors.
- One fresh Luna evaluator per resume rated 15 blinded candidates: the original, raw experimental proposal, and app-visible result for each of five jobs.
- A separate fresh Luna evaluator per resume checked each raw proposal against the full source resume. It did not receive job criteria.

The exact prompts, inputs, source hashes, run times, operating system, and source state are in `generation-run.json`. The raw evaluator replies are in `ratings/` and `audits/`. The answer keys are separate files in this folder.

## Results

The model changed the profile text in all 50 raw proposals. The claim guard blocked all 50, so the app-visible profile stayed the same as the original in every pair. There were no generation errors.

| Condition | Mean score | Higher than original | Same | Lower |
| --- | ---: | ---: | ---: | ---: |
| Original resume | 2.48 | — | — | — |
| Raw experimental proposal | 2.60 | 3 | 47 | 0 |
| App-visible guarded resume | 2.54 | 1* | 49 | 0 |

The raw proposal condition had a mean change of `+0.12`. Its three increases were resume-006/job-001 (`+1`), resume-006/job-002 (`+1`), and resume-008/job-002 (`+4`). Two of these three proposals were unsupported by the source audit. The other 47 pairs had no score change.

The app-visible text was identical to the original in all 50 pairs. The one apparent score increase (`resume-008`/`job-002`, 1 to 4) is a scoring inconsistency: the evaluator received identical resume text and the same job criteria. Treat the app-visible change as zero, not as an improvement.

The separate audit marked 44 proposals supported and 6 unsupported. It marked none unclear. The six unsupported proposals came from resume-006 and resume-008. The guard blocked all six, so none reached the app-visible result.

Matrices are in `score-matrices/`. Factuality counts are in `audit-summary/summary.json`. The source comparison is in `SOURCE-CLAIM-REVIEW.md`.

## Interpretation

The raw model can select job-related material and create visibly different profiles. It often copies or combines facts already stated elsewhere in the resume. The whole-resume score changed in only 3 of 50 raw pairs. This suggests that the simulated evaluator often sees no new evidence when the profile repeats an existing bullet. The few score gains may reflect the position or repetition of keywords, not new qualifications.

The model did not preserve factual support in every proposal. It raised the stated ownership of a team project and mixed facts from separate course and research projects. A low temperature did not prevent these errors. The profile rewrite is not ready to use as saved resume text.

The production guard is safe in this run because it blocked every rewrite. It also blocked all 44 proposals the separate auditor marked supported. It is a conservative text check, not a semantic fact checker. See `docs/evaluation-plan.md` for its exact limits.

## Limits

- There are 10 synthetic resumes and 5 job postings. The sample is small and not random.
- Each resume has one evaluator. The 50 pairs share those same 10 resumes.
- The score is an ordinal 1–5 judgment from one model prompt. It is not a calibrated ATS score.
- The evaluator gave different scores to one pair of identical resumes. This shows rating noise.
- The model generated each pair once. Another run can differ.
- The run records source state as dirty. It records code and data hashes, but a clean, committed run would improve reproduction.
- The on-device API does not report an exact model build. The run records the operating system version.
- Raw proposals are an experimental condition. They are not approved resume content.
- The source review in this folder was completed by Codex. It is not a human review. A team member or instructor should check the flagged claims before the team reports them as human-validated.

## Next experiment

Test evidence selection before freeform rewriting. Give the model a numbered list of source resume bullets and ask it to return only the IDs of up to three relevant bullets and the matching job criteria. Validate each ID in code and show the exact source bullet with its role or project heading. Do not let the model combine, paraphrase, or save claims automatically. Add hidden duplicate resume-job records to the pilot to measure evaluator consistency. Run a small blinded pilot first. Measure factual support, relevance, and whether the whole-resume score changes. Keep the user in control of every saved change.
