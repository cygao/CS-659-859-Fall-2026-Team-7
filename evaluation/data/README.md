# Evaluation Data

Keep data used by the experiment in this folder. The approved proposal calls for 10 synthetic resumes and 5 real entry-level software job postings. It then forms 50 resume and job pairs.

Separate prompt-development examples from verification examples. Record each data source and dataset version. Use synthetic resumes only. Follow course rules for job posting text. Do not put real applicant data or secrets here.

Do not tune prompts on the verification set. Do not add results or claim a method until the team records it in `docs/evaluation-plan.md`.

`factual-preservation/` contains synthetic development and verification sets for the checkpoint guard. Each case has a human review question. Keep these sets separate from the course experiment. Freeze prompt and guard changes before collecting verification results.

`test_data/resumes.json` and `test_data/jobs.json` contain the course experiment inputs. Each resume has one fixed `evaluation_passage`. Each job has a short `evaluation_context` selected from role responsibilities and qualifications. The collector uses these fields and keeps the complete source text for review. Do not change the passages or contexts after collection starts. A change creates a new dataset version and requires new hashes.

`evidence-id-pilot-2026-12/pairs.json` contains ten synthetic resume-job pairs and candidate evidence IDs for an exploratory pilot. Each candidate has a source context and a source quote. The pilot checks that both strings occur in the source resume before it uses the candidate. This check confirms text provenance. It does not confirm the meaning or truth of a claim. Keep the pair file fixed during a run. A change creates a new version and new hashes.

`evidence-id-benchmark-2026-12/pairs.json` expands the reviewed candidate lists to all 50 resume-job pairs. It reuses each resume's fixed source-evidence catalog for each of the five jobs. The model selects from this catalog; it does not extract claims from unstructured text. The collector records the dataset hash.
