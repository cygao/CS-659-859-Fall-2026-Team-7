# Evaluation Results

Store run records and summaries here. Keep raw model outputs separate from summary tables. Record the generator providers, separate LLM judge, prompt versions, dataset split, and date for each run.

Read [the study synthesis](STUDY-SYNTHESIS-2026-12.md) for the overall findings, limits, and recommended next investigations.

Report score changes and the counts that improved, stayed the same, or decreased. State that an LLM judge does not establish actual ATS behavior or hiring outcomes. Do not write results before the team completes a run.

The completed 50-pair ATS-style run from 2026-12-11 is in `ats-style-2026-12-11/`. It contains the generation output, blinded evaluator replies, raw-proposal audits, answer keys, and score matrices. Read `STUDY-SUMMARY.md` first. Treat its scores as results from one model prompt, not as real ATS or hiring outcomes.

The profile-tailoring experiment from 2026-12-12 is in `profile-benchmark-2026-12-12/`. Read `STUDY-SUMMARY.md` first. It separates original, raw experimental, and app-visible resume ratings. Its source-support audit and score matrices are separate artifacts. The raw proposals are not approved resume content.

The evidence-ID selection experiments are in `evidence-id-pilot-2026-12-12/` and `evidence-id-benchmark-2026-12-13/`. The pilot tested profile replacement and was incomplete. The full benchmark kept the master resumes intact and added selected source quotes with a length-matched control. Read `evidence-id-benchmark-2026-12-13/RESULTS.md` first. It contains 50 on-device generations, 200 blinded ratings, exact-token diagnostics, and source-preserving variants. Its results do not establish real ATS behavior.
