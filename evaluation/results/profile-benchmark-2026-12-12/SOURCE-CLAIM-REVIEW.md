# Source Claim Review

## Review method

I compared every proposal marked unsupported with its full source resume. I also selected five proposals marked supported with a fixed random seed (`20261212`) and checked each one against its source. I did not use the job posting to decide factual support.

## Unsupported proposals

I confirmed all six unsupported labels.

| Audit ID | Resume and job | Review finding |
| --- | --- | --- |
| `raw-3181847fe7bb613c` | resume-006 / job-003 | The source says “Helped make” the Go worker. The proposal says “Made,” which raises the candidate's ownership. |
| `raw-35f449ab00854cd4` | resume-006 / job-005 | The source says “Helped make” the Go worker. The proposal says “Built,” which raises the candidate's ownership. |
| `raw-e4d3b1c0d6c5952a` | resume-006 / job-001 | The source lists coursework and separate projects. It does not say the candidate built software as coursework. |
| `raw-c9d3834cdc990810` | resume-008 / job-003 | The source describes baseline evaluation as a machine-learning class exercise. It does not say the candidate assisted with it. The proposal joins it to a separate research assistant task. |
| `raw-0bcfeea59eaeaa20` | resume-008 / job-002 | The source assigns data cleaning to a research survey and SQL queries to a transit course project. The proposal joins them as transit data cleaning. It also labels a class exercise as a research project. |
| `raw-2cec4cbe5cadabcd` | resume-008 / job-005 | The source does not say the candidate assisted with the baseline evaluation. That class project is separate from the researcher's summary tables. |

The errors fall into two groups: stronger ownership words and mixing facts from separate projects or work settings. The source audit did not use job criteria, so these findings concern factual support rather than job relevance.

## Supported sample

All five selected examples were supported by their source resumes.

| Audit ID | Resume and job | Review finding |
| --- | --- | --- |
| `raw-03ef245126ab42db` | resume-010 / job-001 | The proposal repeats the internship's Python API, FastAPI, and PostgreSQL work. |
| `raw-59125d1e7ff0c8b1` | resume-009 / job-002 | The proposal preserves the Go worker contribution, tests, and Docker Compose documentation. |
| `raw-802687638dfb1fef` | resume-009 / job-005 | “Assisted with” keeps the source's limited ownership level for the worker. |
| `raw-9ad20680683858a4` | resume-001 / job-004 | The source supports the scheduling portal, SQL optimization, indexes, and dashboard speed improvement. |
| `raw-02c67983695c76ac` | resume-003 / job-002 | The proposal matches the source's GitHub Actions work and stated reduction in manual release steps. |

## Review limits

This source comparison was performed by Codex. It is a separate model-assisted review, not a review by a human participant. A team member or instructor should check these examples before the study describes them as human-validated. The source resumes are synthetic.
