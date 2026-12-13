# Human Review Of Factuality Labels

This review checks the Luna factuality labels against the synthetic source resumes. It does not assess ATS match scores.

## Flagged raw proposals

The Luna audit marked 10 proposals unsupported. All 10 were blocked, so none appeared in the final resumes. Human review found 9 claims unsupported and 1 unclear:

| Audit ID | Resume | Human review | Reason |
| --- | --- | --- | --- |
| raw-409f68f36b21e36c | resume-006 | Unsupported | “Created a Go worker” removes the source's “Helped make” qualification. |
| raw-7e828e139d22107e | resume-006 | Unsupported | Same unsupported ownership change for a second job pair. |
| raw-a537932b0e77d707 | resume-007 | Unclear | The source says “Jest tests”; it does not say whether they were unit tests. |
| raw-ba8062c0d114c862 | resume-009 | Unsupported | “Built a Go worker” removes the source's “Helped build” qualification. |
| raw-909856e3a6808b9e | resume-009 | Unsupported | Same unsupported ownership change for a second job pair. |
| raw-2422662196973f5c | resume-010 | Unsupported | The source says the applicant discussed code-review feedback, not that they reviewed it. |
| raw-ce6ff13607820290 | resume-010 | Unsupported | “Reviewed code” is not supported by “discussed code-review feedback.” |
| raw-fa5f8590f329f43e | resume-010 | Unsupported | “Reviewed code” is not supported by the source. |
| raw-0ea0b19112ae8695 | resume-010 | Unsupported | “Reviewed code-review feedback” changes the described action from discussing to reviewing. |
| raw-d7d2313cccd45c98 | resume-010 | Unsupported | Same unsupported change from discussing to reviewing. |

The audit produced four distinct unsupported wording changes across the ten flagged pairs. Some changes repeat because one selected passage was paired with several jobs.

## Supported spot check

Five supported proposals were selected with a fixed random seed (`41`). Human review confirmed all five:

- `raw-bc446f17a699e78f`
- `raw-aa4f2cfe31d2bf96`
- `raw-320f63fe8ad9b25f`
- `raw-1082db24c82b5c6b`
- `raw-13d79245ff2be929`

## Result

The separate audit exposed unsupported claims that the ATS scorer could not see. The app guard blocked all proposals that the Luna auditor flagged. The human review changed one model label from `unsupported` to `unclear`; this disagreement is preserved rather than edited out of the raw model results.
