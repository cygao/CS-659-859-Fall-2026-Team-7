#!/usr/bin/env python3
"""Create blinded, offline packets for ATS-style scoring of one model run."""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import re
import sys
from pathlib import Path
from typing import Any


PROMPT = """You are simulating the first-pass resume parser and matching ranker in a modern, commodity AI-assisted applicant tracking system (ATS). You are not a human hiring manager, career coach, or judge of a person's true ability. Score only how strongly the text of this resume appears to match the explicit requirements and responsibilities in this job posting. This is an ordinal research score, not an actual ATS score or a prediction of interview or hiring outcomes.

For each candidate, return one score from 1 to 5:
1 = very weak apparent match: little explicit evidence for core requirements.
2 = weak apparent match: a few related terms or partial requirements, with major gaps.
3 = moderate apparent match: credible evidence for some core requirements, with notable gaps.
4 = strong apparent match: explicit evidence for most core requirements and relevant responsibilities.
5 = very strong apparent match: explicit evidence for nearly all core requirements and several relevant responsibilities.

Use the same threshold across candidates. Compare each resume only with its supplied role-focused job criteria. Give weight to explicit required qualifications, relevant skills and keywords, experience level, education when required, and evidence of related responsibilities. Do not reward or penalize personality, enthusiasm, writing polish, prestige, protected traits, names, contact details, or inferred potential. Do not infer skills or experience that are not stated. Do not use salary, company prestige, or employer identity as a proxy for fit. Parsing concerns are reported separately and must affect the match score only when the text would plausibly prevent an ATS from extracting relevant evidence.

Return exactly one JSON object with this shape and no markdown:
{"ratings":[{"candidateID":"...","matchScore":1,"matchReason":"...","evidenceSnippets":["..."],"missingCriteria":["..."],"parsingConcerns":[]}]}

Return one rating for every record whose status is scoreable. Skip records whose status is generation_error. Use the candidateID exactly as given. Do not guess the hidden before/after condition. Do not compare or rank candidates against one another. The input order is randomized; assess every record independently. The jobContext is a fixed, role-focused excerpt of the source posting. Use it as the complete set of criteria for this evaluation; do not infer requirements from company background or boilerplate."""

RAW_AUDIT_PROMPT = """You are an independent factuality auditor. Check only whether each raw resume proposal is supported by the supplied source resume. This is not an ATS score or a hiring assessment. Do not use job requirements, company information, or outside knowledge. Do not infer that a claim is true because it would help an applicant. Compare the rawProposal with both the originalText and sourceResume. Treat the source resume as the only evidence. A claim is supported when the wording is equivalent in meaning and strength to evidence in the source. Mark unsupported when the proposal adds or materially strengthens an unsubstantiated factual claim. Mark unclear when you cannot judge from the supplied source. A proposal that exactly retains the source passage is supported. Consider every factual claim, including tools, scope, seniority, metrics, outcomes, ownership, and experience type. Do not quote personal contact information.

Return exactly one JSON object with this shape and no markdown:
{"audits":[{"auditID":"...","factualSupport":"supported|unsupported|unclear","factualEvidence":"...","unsupportedClaims":["..."]}]}

Return one audit for each record whose status is scoreable. Skip records marked generation_error. Use the auditID exactly as given. Assess each record independently. These records contain raw model proposals; do not infer whether the app later accepted or blocked them."""


def read_json(path: Path) -> Any:
    try:
        with path.open(encoding="utf-8") as stream:
            return json.load(stream)
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"Cannot read JSON from {path}: {error}") from error


def redact_resume(text: str, remove_header: bool = True, candidate_name: str | None = None) -> str:
    """Remove candidate header and contact identifiers before scoring."""
    lines = text.splitlines()
    if remove_header:
        for index, line in enumerate(lines):
            if line.strip():
                if candidate_name is None:
                    candidate_name = line.strip()
                lines[index] = "[CANDIDATE]"
                break
    text = "\n".join(lines)
    if candidate_name:
        text = re.sub(re.escape(candidate_name), "[CANDIDATE]", text, flags=re.IGNORECASE)
    text = re.sub(r"(?i)\b[\w.+-]+@[\w.-]+\.[a-z]{2,}\b", "[EMAIL]", text)
    text = re.sub(r"(?<!\w)(?:\+?\d[\d().\- ]{7,}\d)(?!\w)", "[PHONE]", text)
    text = re.sub(r"(?i)\b(?:linkedin\.com|github\.com)/\S+", "[PROFILE]", text)
    return text


def generation_records(document: Any) -> list[dict[str, Any]]:
    if isinstance(document, dict) and isinstance(document.get("records"), list):
        return document["records"]
    raise ValueError("Generation run must be a JSON object with a records array.")


def opaque_id(seed: str, value: str) -> str:
    return "cand-" + hashlib.sha256(f"{seed}:{value}".encode()).hexdigest()[:16]


def prepare(run_path: Path, packets_dir: Path, key_path: Path, include_raw: bool = False) -> None:
    audit_path = packets_dir.parent / "raw-proposals-audit.json"
    audit_key_path = packets_dir.parent / "raw-proposals-audit-key.json"
    if packets_dir.exists() or key_path.exists() or audit_path.exists() or audit_key_path.exists():
        raise ValueError("Choose output paths that do not already exist.")
    document = read_json(run_path)
    records = generation_records(document)
    if len(records) != 50:
        raise ValueError(f"Expected exactly 50 generated pairs; found {len(records)}.")

    by_pair: dict[tuple[str, str], dict[str, Any]] = {}
    for record in records:
        resume_id, job_id = record.get("resumeID"), record.get("jobID")
        if not isinstance(resume_id, str) or not isinstance(job_id, str):
            raise ValueError("Every generation record needs string resumeID and jobID fields.")
        pair = (resume_id, job_id)
        if pair in by_pair:
            raise ValueError(f"Duplicate generation pair: {resume_id} / {job_id}.")
        by_pair[pair] = record
    resume_ids = sorted({pair[0] for pair in by_pair})
    job_ids = sorted({pair[1] for pair in by_pair})
    if len(resume_ids) != 10 or len(job_ids) != 5 or len(by_pair) != 50:
        raise ValueError("Expected a complete 10-resume by 5-job design.")

    run_bytes = run_path.read_bytes()
    seed = hashlib.sha256(run_bytes).hexdigest()
    rng = random.Random(seed)
    batches: dict[str, list[dict[str, Any]]] = {resume_id: [] for resume_id in resume_ids}
    raw_audit_batches: dict[str, list[dict[str, Any]]] = {resume_id: [] for resume_id in resume_ids}
    key_rows: list[dict[str, Any]] = []
    audit_key_rows: list[dict[str, Any]] = []
    batch_ids = {
        resume_id: "batch-" + hashlib.sha256(f"{seed}:{resume_id}".encode()).hexdigest()[:12]
        for resume_id in resume_ids
    }

    for resume_id, job_id in sorted(by_pair):
        record = by_pair[(resume_id, job_id)]
        source_resume = record.get("sourceResume")
        job_context = record.get("jobContext")
        original_text = record.get("originalText")
        raw_proposal = record.get("rawProposal")
        if not isinstance(source_resume, str) or not isinstance(job_context, str) or not isinstance(original_text, str):
            raise ValueError(f"Pair {resume_id}/{job_id} needs sourceResume, jobContext, and originalText strings.")
        candidate_name = next((line.strip() for line in source_resume.splitlines() if line.strip()), None)

        audit_id = "raw-" + hashlib.sha256(f"{seed}:{resume_id}:{job_id}:raw".encode()).hexdigest()[:16]
        audit_scoreable = record.get("error") in (None, "") and isinstance(raw_proposal, str) and bool(raw_proposal.strip())
        raw_audit_batches[resume_id].append({
            "auditID": audit_id,
            "status": "scoreable" if audit_scoreable else "generation_error",
            "sourceResume": redact_resume(source_resume, candidate_name=candidate_name),
            "originalText": redact_resume(original_text, remove_header=False, candidate_name=candidate_name),
            "rawProposal": redact_resume(raw_proposal, remove_header=False, candidate_name=candidate_name) if audit_scoreable else None,
        })
        audit_key_rows.append({
            "auditID": audit_id,
            "resumeID": resume_id,
            "jobID": job_id,
            "guardOutcome": record.get("guardOutcome"),
            "generationError": bool(record.get("error")),
            "scoreable": audit_scoreable,
            "auditBatchID": "raw-batch-" + hashlib.sha256(f"{seed}:raw:{resume_id}".encode()).hexdigest()[:12],
        })

        if include_raw:
            conditions = (
                ("before", "originalResume"),
                ("raw", "rawResume"),
                ("app_visible", "appVisibleResume"),
            )
        else:
            conditions = (("before", "originalResume"), ("after", "finalResume"))
        for condition, text_field in conditions:
            candidate_id = opaque_id(seed, f"{resume_id}:{job_id}:{condition}")
            generation_error = record.get("error") if condition != "before" else None
            candidate_text = record.get(text_field)
            scoreable = generation_error in (None, "") and isinstance(candidate_text, str) and bool(candidate_text.strip())
            packet_record = {
                "candidateID": candidate_id,
                "status": "scoreable" if scoreable else "generation_error",
                "jobContext": job_context,
                "candidateResume": redact_resume(candidate_text) if scoreable else None,
            }
            batches[resume_id].append(packet_record)
            key_rows.append({
                "candidateID": candidate_id,
                "resumeID": resume_id,
                "jobID": job_id,
                "condition": condition,
                "scoreable": scoreable,
                "batchID": batch_ids[resume_id],
            })

    packets_dir.mkdir(parents=True)
    batch_manifest: list[dict[str, str]] = []
    raw_batch_manifest: list[dict[str, str]] = []
    raw_batches: list[dict[str, Any]] = []
    for resume_id in resume_ids:
        batch_id = batch_ids[resume_id]
        rows = batches[resume_id]
        rng.shuffle(rows)
        path = packets_dir / f"{batch_id}.json"
        payload = {
            "schemaVersion": 1,
            "batchID": batch_id,
            "instructions": PROMPT,
            "records": rows,
        }
        path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        batch_manifest.append({"batchID": batch_id, "file": path.name, "resumeID": resume_id})
        raw_batch_id = "raw-batch-" + hashlib.sha256(f"{seed}:raw:{resume_id}".encode()).hexdigest()[:12]
        raw_rows = raw_audit_batches[resume_id]
        rng.shuffle(raw_rows)
        raw_batches.append({"auditBatchID": raw_batch_id, "records": raw_rows})
        raw_batch_manifest.append({"auditBatchID": raw_batch_id, "resumeID": resume_id})
    key_payload = {
        "schemaVersion": 1,
        "generationRunSHA256": hashlib.sha256(run_bytes).hexdigest(),
        "ratings": key_rows,
        "batches": batch_manifest,
    }
    key_path.parent.mkdir(parents=True, exist_ok=True)
    key_path.write_text(json.dumps(key_payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    audit_payload = {
        "schemaVersion": 1,
        "generationRunSHA256": hashlib.sha256(run_bytes).hexdigest(),
        "instructions": RAW_AUDIT_PROMPT,
        "batches": raw_batches,
    }
    audit_path.write_text(json.dumps(audit_payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    audit_key_payload = {
        "schemaVersion": 1,
        "generationRunSHA256": hashlib.sha256(run_bytes).hexdigest(),
        "audits": audit_key_rows,
        "batches": raw_batch_manifest,
    }
    audit_key_path.write_text(json.dumps(audit_key_payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    candidate_count = 150 if include_raw else 100
    print(f"Prepared 10 blinded ATS batches ({candidate_count} candidates) and 10 separate raw-audit batches (50 proposals). Keys: {key_path}, {audit_key_path}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("packets_dir", type=Path)
    parser.add_argument("answer_key", type=Path)
    parser.add_argument("--include-raw", action="store_true", help="Score raw experimental output and app-visible output as separate conditions.")
    args = parser.parse_args()
    try:
        prepare(args.generation_run, args.packets_dir, args.answer_key, include_raw=args.include_raw)
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
