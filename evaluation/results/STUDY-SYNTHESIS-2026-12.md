# Resume Tailoring Study: Summary and Next Questions

## Executive summary

The study tested whether an Apple on-device model can tailor synthetic resumes to real job postings without adding unsupported claims. It used 10 synthetic resumes and 5 job postings, for 50 resume-job pairs.

The model did not improve the final whole-resume ATS-style score in the full evidence-selection study. The selected version scored higher than the original in 0 pairs, the same in 49, and lower in 1. It did select text with more exact job-context terms than a length-matched control in 31 pairs. This term count is not a measure of meaning or actual ATS behavior.

The clearest result is a tradeoff. Freeform rewriting created visible, role-focused text, but it also made unsupported changes. Exact evidence selection kept the source words, but it did not increase the whole-resume scores. The Apple model can help find and surface existing evidence. This study does not show that it can safely and reliably polish a resume for better ATS outcomes.

## Study design

- The resumes are synthetic. The job postings are real.
- The model under test is Apple's on-device Foundation Models service. The run records the operating system, but the API does not give an exact model build.
- The evaluator is a separate Luna model. It gives an ordinal score from 1 to 5 for apparent match with the supplied job criteria.
- The scores are model judgments. They are not real ATS results, hiring decisions, or predictions.
- The team tested freeform rewriting, exact quote selection, and evidence-ID selection.

## Results by experiment

### Freeform sentence and profile pilots

The early sentence prompt often returned the same text or made a small wording change. One proposal changed “discussed” to “reviewed” and strengthened the claim. Lowering temperature did not remove this risk.

A later 50-pair profile-rewrite run used temperature `0.0`. It changed all 50 raw profiles. The production `ClaimGuard` blocked all 50, so the app-visible text stayed unchanged. A separate source audit marked 44 proposals supported and 6 unsupported. The raw whole-resume scores increased in 3 pairs, stayed the same in 47, and decreased in none. Two of the three increases had unsupported claims. The mean raw score change was `+0.12` points. One evaluator scored identical original and app-visible text differently; treat that result as evaluator noise.

These results show that a low temperature does not prevent unsupported edits. The strict guard prevented those edits from reaching the app. It also blocked all 44 proposals that the separate audit marked supported.

### Evidence-ID profile pilot

The model selected exact source evidence by ID for 10 pairs. All selected IDs were valid. In 9 complete blinded rating batches, every version of a resume received the same score. One evaluator declined a batch. This pilot was incomplete, and it did not show that replacing a profile with a source bullet improves whole-resume scores.

### Source-quoted highlights pilot

The next treatment kept the full resume and added up to two selected source excerpts after the profile. A length-matched control added other excerpts from the same source resume. The model used temperature `0.0` and selected two IDs in all 10 pilot pairs.

The selected text had more exact job-context terms than the control in 7 pairs, fewer in 2, and the same number in 1. This supported an exploratory 50-pair run.

### Full 50-pair highlight benchmark

The model completed all 50 calls without a generation error. It selected valid IDs in all 50 pairs: two excerpts in 44 pairs and one excerpt in 6. Code added only source-catalog text and kept every original resume character outside the new section.

The lexical diagnostic found more exact job-context terms in selected excerpts than in the matched control in 31 pairs, fewer in 10, and the same number in 9. The mean counts were 3.08 terms for selected excerpts and 2.22 for control excerpts. The diagnostic counts exact tokens. It does not recognize synonyms or assess meaning.

Ten fresh Luna evaluators scored 200 blinded records. Each evaluator rated five job pairs in four conditions: original, selected excerpts, control excerpts, and duplicate original.

| Condition | Mean score |
| --- | ---: |
| Original | 2.62 |
| Selected excerpts | 2.58 |
| Control excerpts | 2.60 |
| Duplicate original | 2.62 |

The selected version scored higher than the original in 0 pairs, stayed the same in 49, and scored lower in 1. It scored higher than the control in 1 pair, stayed the same in 48, and scored lower in 1. The duplicate original received the same score as the original in all 50 pairs.

The one decrease was resume-008/job-003. The model selected a database course project and a machine-learning course project for a production-infrastructure role. The source text was exact, but the selection was a weak match for the role. This case shows that source support does not prove relevance.

## What we learned

1. **The on-device model can select source evidence.** All 50 full-run selections used valid IDs. Most selected blocks had more exact job terms than a length-matched control.
2. **Keyword overlap did not raise whole-resume scores.** The selected text already appeared elsewhere in each full resume. The evaluator gave nearly the same score to each version.
3. **Freeform rewriting can strengthen or combine claims.** Temperature `0.0` did not prevent this. Separate audits found 6 unsupported proposals in the full profile run.
4. **The production guard is conservative.** It blocks any change to the ordered tokens in the selected passage. This protects the source text, but also blocks supported paraphrases. It does not understand meaning or prove truth.
5. **Evidence selection still needs a relevance check.** A source quote can be exact and still be a poor match for the job, as resume-008/job-003 shows.
6. **The current benchmark has limits.** The candidate catalog was prepared before inference. The model selected from grouped evidence; it did not find evidence in an unstructured resume. The highlights repeat claims already present. The exact-token count is only a lexical diagnostic.

## Recommended future investigations

### 1. Test reordering without duplication

Move selected complete resume sections or bullets to a more visible position. Remove the old copy so the resume contains each claim once. Compare this version with a length-matched random reorder and the original. First test 10 pairs. Keep the full text unchanged apart from order. Measure whole-resume ratings, criterion-level evidence, and context preservation.

### 2. Test source-grounded paraphrasing with human review

Ask the model to propose one rewritten claim and cite the exact source lines. Keep each proposal separate. Have two reviewers label support, strength, and experience context without seeing the job. Then have separate reviewers assess relevance. Measure how often the guard blocks supported text and how often reviewers find an unsupported change. Do not save raw proposals as accepted resume text.

### 3. Test evidence discovery

The current evidence catalog was prepared before model inference. Test whether a model can find source passages in a full resume. Compare its selected spans with human-labeled evidence spans. Measure precision, recall, missing context, and false matches. Include examples where no source evidence supports a job criterion.

### 4. Test evaluator reliability and sensitivity

Use more than one evaluator model and include human reviewers. Keep duplicate text controls. Add known positive and negative examples so the team can see whether a rating method detects a change when evidence is added, removed, or moved. Report agreement and missing ratings.

### 5. Test prompt and model robustness

Repeat the same pairs across multiple runs. Compare temperature `0.0` with one higher setting only after the source-grounded method is fixed. Record the exact prompt, system version, input hashes, and source revision for every run. This will show whether the same resume and job produce the same selection.

### 6. Test fairness with controlled synthetic pairs

Create synthetic resumes with equal qualifications and vary one demographic proxy at a time. Keep all other text fixed. Ask evaluators to ignore names and personal details, then measure score changes. Use no real applicant data. Review the design with the instructor before collecting results.

## Recommended claim for the class report

A careful report can say: “On 50 synthetic resume-job pairs, an Apple on-device model selected source excerpts that often contained more exact job-context terms than a length-matched control. A separate 1–5 model evaluator did not rate the selected whole resumes higher. Freeform profile rewriting had some raw score increases, but two of the three increases had unsupported claims. The production text guard blocked all rewrites. These findings suggest that evidence selection can improve lexical emphasis, but this study does not show reliable ATS-score improvement or safe automated resume rewriting.”

Do not claim that the app improves hiring outcomes or that it predicts a real ATS score.

## Reproduction files

- [Freeform profile benchmark](profile-benchmark-2026-12-12/STUDY-SUMMARY.md)
- [Evidence-ID pilot](evidence-id-pilot-2026-12-12/v2/RESULTS.md)
- [Full evidence-ID benchmark](evidence-id-benchmark-2026-12-13/RESULTS.md)
- [Evaluation protocol](../../docs/evaluation-plan.md)
