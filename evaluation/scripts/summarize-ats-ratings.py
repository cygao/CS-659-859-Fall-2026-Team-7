#!/usr/bin/env python3
"""Validate blinded ATS ratings and write score matrices and run counts."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import sys
from collections import Counter
from pathlib import Path
from typing import Any


SUPPORT_VALUES = {"supported", "unsupported", "unclear"}


def read_json(path: Path) -> Any:
    try:
        with path.open(encoding="utf-8") as stream:
            return json.load(stream)
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"Cannot read JSON from {path}: {error}") from error


def records(document: Any, field: str) -> list[dict[str, Any]]:
    if not isinstance(document, dict) or not isinstance(document.get(field), list):
        raise ValueError(f"Expected a JSON object with a {field} array.")
    return document[field]


def write_matrix(path: Path, resume_ids: list[str], job_ids: list[str], values: dict[tuple[str, str], Any]) -> None:
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["resumeID", *job_ids])
        for resume_id in resume_ids:
            writer.writerow([resume_id, *[values.get((resume_id, job_id), "") for job_id in job_ids]])


def summarize(
    run_path: Path,
    key_path: Path,
    ratings_path: Path,
    raw_audit_key_path: Path,
    raw_audit_ratings_path: Path,
    output_dir: Path,
) -> None:
    if output_dir.exists():
        raise ValueError("Choose an output directory that does not already exist.")
    run = read_json(run_path)
    key = read_json(key_path)
    rating_doc = read_json(ratings_path)
    raw_audit_key = read_json(raw_audit_key_path)
    raw_audit_rating_doc = read_json(raw_audit_ratings_path)
    generation = records(run, "records")
    key_rows = records(key, "ratings")
    rating_rows = records(rating_doc, "ratings")
    raw_audit_rows = records(raw_audit_key, "audits")
    raw_audit_ratings = records(raw_audit_rating_doc, "audits")
    if len(generation) != 50 or len(key_rows) != 100 or len(raw_audit_rows) != 50:
        raise ValueError("Expected 50 generation pairs, 100 blinded key entries, and 50 raw-audit key entries.")
    run_hash = hashlib.sha256(run_path.read_bytes()).hexdigest()
    if key.get("generationRunSHA256") != run_hash:
        raise ValueError("The ATS answer key was prepared from a different generation run.")
    if raw_audit_key.get("generationRunSHA256") != run_hash:
        raise ValueError("The raw-audit key was prepared from a different generation run.")

    generation_by_pair = {(row.get("resumeID"), row.get("jobID")): row for row in generation}
    if len(generation_by_pair) != 50 or len(generation_by_pair) != len(generation):
        raise ValueError("Generation run has duplicate or missing pair keys.")

    key_by_id: dict[str, dict[str, Any]] = {}
    key_conditions: set[tuple[str, str, str]] = set()
    for row in key_rows:
        candidate_id = row.get("candidateID")
        if not isinstance(candidate_id, str) or candidate_id in key_by_id:
            raise ValueError("The answer key has a missing or duplicate candidateID.")
        condition_key = (row.get("resumeID"), row.get("jobID"), row.get("condition"))
        if condition_key in key_conditions:
            raise ValueError(f"Duplicate before/after assignment in answer key: {condition_key}.")
        key_conditions.add(condition_key)
        if not isinstance(row.get("scoreable"), bool):
            raise ValueError(f"Invalid scoreable flag for {candidate_id}.")
        key_by_id[candidate_id] = row
    expected_conditions = {
        (resume_id, job_id, condition)
        for resume_id, job_id in generation_by_pair
        for condition in ("before", "after")
    }
    if key_conditions != expected_conditions:
        raise ValueError("Answer key does not map exactly one before and after candidate for every pair.")

    audit_key_by_id: dict[str, dict[str, Any]] = {}
    audit_key_pairs: set[tuple[str, str]] = set()
    for row in raw_audit_rows:
        audit_id = row.get("auditID")
        pair = (row.get("resumeID"), row.get("jobID"))
        if not isinstance(audit_id, str) or audit_id in audit_key_by_id:
            raise ValueError("The raw-audit key has a missing or duplicate auditID.")
        if pair in audit_key_pairs:
            raise ValueError(f"Duplicate raw-audit pair: {pair}.")
        audit_key_pairs.add(pair)
        if not isinstance(row.get("scoreable"), bool):
            raise ValueError(f"Invalid raw-audit scoreable flag for {audit_id}.")
        generation_row = generation_by_pair.get(pair)
        if generation_row is None or row.get("guardOutcome") != generation_row.get("guardOutcome"):
            raise ValueError(f"Raw-audit key does not match generation pair or guard status: {audit_id}.")
        if row.get("generationError") is not bool(generation_row.get("error")):
            raise ValueError(f"Raw-audit key generation-error status differs from generation record: {audit_id}.")
        expected_scoreable = not bool(generation_row.get("error")) and isinstance(generation_row.get("rawProposal"), str) and bool(generation_row["rawProposal"].strip())
        if row.get("scoreable") is not expected_scoreable:
            raise ValueError(f"Raw-audit scoreable status differs from generation record: {audit_id}.")
        audit_key_by_id[audit_id] = row
    if audit_key_pairs != set(generation_by_pair):
        raise ValueError("Raw-audit key does not map exactly one audit ID to each generation pair.")

    score_by_id: dict[str, dict[str, Any]] = {}
    for rating in rating_rows:
        candidate_id = rating.get("candidateID")
        forbidden_fields = {"factualSupport", "factualEvidence", "sourceResume", "rawProposal"}.intersection(rating)
        if forbidden_fields:
            raise ValueError(f"ATS rating must not contain source or factual-audit fields: {candidate_id}.")
        score = rating.get("matchScore")
        if candidate_id not in key_by_id:
            raise ValueError(f"Unknown candidateID in ratings: {candidate_id}.")
        if candidate_id in score_by_id:
            raise ValueError(f"Duplicate rating: {candidate_id}.")
        if not isinstance(score, int) or isinstance(score, bool) or not 1 <= score <= 5:
            raise ValueError(f"Invalid 1-5 matchScore for {candidate_id}.")
        if not isinstance(rating.get("matchReason"), str):
            raise ValueError(f"Missing matchReason for {candidate_id}.")
        for list_field in ("evidenceSnippets", "missingCriteria", "parsingConcerns"):
            if not isinstance(rating.get(list_field), list) or not all(isinstance(value, str) for value in rating[list_field]):
                raise ValueError(f"Invalid {list_field} for {candidate_id}.")
        score_by_id[candidate_id] = rating

    expected_score_ids = {row["candidateID"] for row in key_rows if row.get("scoreable") is True}
    if set(score_by_id) != expected_score_ids:
        missing = sorted(expected_score_ids - set(score_by_id))
        unexpected = sorted(set(score_by_id) - expected_score_ids)
        raise ValueError(f"Ratings are incomplete or include unscoreable records; missing={len(missing)}, unexpected={len(unexpected)}.")

    raw_audit_rating_by_id: dict[str, dict[str, Any]] = {}
    for rating in raw_audit_ratings:
        audit_id = rating.get("auditID")
        if audit_id not in audit_key_by_id:
            raise ValueError(f"Unknown auditID in raw-proposal ratings: {audit_id}.")
        if audit_id in raw_audit_rating_by_id:
            raise ValueError(f"Duplicate raw-proposal factuality rating: {audit_id}.")
        if rating.get("factualSupport") not in SUPPORT_VALUES:
            raise ValueError(f"Invalid factualSupport for raw proposal {audit_id}.")
        if not isinstance(rating.get("factualEvidence"), str):
            raise ValueError(f"Missing factualEvidence for raw proposal {audit_id}.")
        claims = rating.get("unsupportedClaims")
        if not isinstance(claims, list) or not all(isinstance(value, str) for value in claims):
            raise ValueError(f"Invalid unsupportedClaims for raw proposal {audit_id}.")
        raw_audit_rating_by_id[audit_id] = rating
    expected_raw_audit_ids = {audit_id for audit_id, row in audit_key_by_id.items() if row.get("scoreable") is True}
    if set(raw_audit_rating_by_id) != expected_raw_audit_ids:
        missing = sorted(expected_raw_audit_ids - set(raw_audit_rating_by_id))
        unexpected = sorted(set(raw_audit_rating_by_id) - expected_raw_audit_ids)
        raise ValueError(f"Raw-proposal audits are incomplete or include unscoreable records; missing={len(missing)}, unexpected={len(unexpected)}.")

    resume_ids = sorted({row["resumeID"] for row in key_rows})
    job_ids = sorted({row["jobID"] for row in key_rows})
    if len(resume_ids) != 10 or len(job_ids) != 5:
        raise ValueError("The key must contain 10 resumes and 5 jobs.")
    condition_score: dict[tuple[str, str, str], int] = {}
    final_support_counts: dict[str, Counter[str]] = {"before": Counter(), "after": Counter()}
    raw_audit_id_by_pair = {
        (row["resumeID"], row["jobID"]): audit_id
        for audit_id, row in audit_key_by_id.items()
    }
    for candidate_id, row in key_by_id.items():
        condition = row.get("condition")
        if condition not in {"before", "after"}:
            raise ValueError(f"Invalid condition for {candidate_id}.")
        if row.get("scoreable") is not True:
            continue
        rating = score_by_id[candidate_id]
        resume_id, job_id = row["resumeID"], row["jobID"]
        generation_row = generation_by_pair[(resume_id, job_id)]
        key = (resume_id, job_id, condition)
        condition_score[key] = rating["matchScore"]
        if condition == "before":
            if generation_row.get("originalResume") != generation_row.get("sourceResume"):
                raise ValueError(f"Before resume is not the source resume for {resume_id}/{job_id}.")
            final_support_counts[condition]["supported"] += 1
        else:
            guard_status = generation_row.get("guardOutcome")
            if guard_status == "blocked":
                if (generation_row.get("finalText") != generation_row.get("originalText")
                        or generation_row.get("finalResume") != generation_row.get("originalResume")):
                    raise ValueError(f"Blocked proposal changed the user-visible resume for {resume_id}/{job_id}.")
                final_support_counts[condition]["supported"] += 1
            elif guard_status == "passed":
                if generation_row.get("finalText") != generation_row.get("rawProposal"):
                    raise ValueError(f"Passed proposal differs from visible final text for {resume_id}/{job_id}.")
                audit_id = raw_audit_id_by_pair[(resume_id, job_id)]
                final_support_counts[condition][raw_audit_rating_by_id[audit_id]["factualSupport"]] += 1
            else:
                raise ValueError(f"Successful generation has unknown guard outcome for {resume_id}/{job_id}.")

    raw_support_counts: Counter[str] = Counter()
    raw_support_by_guard: dict[str, Counter[str]] = {}
    for audit_id, rating in raw_audit_rating_by_id.items():
        guard_status = str(audit_key_by_id[audit_id].get("guardOutcome") or "unknown").lower()
        raw_support_counts[rating["factualSupport"]] += 1
        raw_support_by_guard.setdefault(guard_status, Counter())[rating["factualSupport"]] += 1

    before: dict[tuple[str, str], Any] = {}
    after: dict[tuple[str, str], Any] = {}
    delta: dict[tuple[str, str], Any] = {}
    for resume_id in resume_ids:
        for job_id in job_ids:
            pair = (resume_id, job_id)
            before_value = condition_score.get((resume_id, job_id, "before"), "")
            after_value = condition_score.get((resume_id, job_id, "after"), "")
            before[pair], after[pair] = before_value, after_value
            delta[pair] = after_value - before_value if before_value != "" and after_value != "" else ""

    counts = {
        "pairs": 50,
        "unchangedFinalText": sum(
            not row.get("error") and row.get("originalText") == row.get("finalText")
            for row in generation
        ),
        "guardBlocked": sum(str(row.get("guardOutcome", "")).lower() == "blocked" for row in generation),
        "generationErrors": sum(bool(row.get("error")) for row in generation),
        "finalResumeFactualSupport": {condition: dict(final_support_counts[condition]) for condition in ("before", "after")},
        "rawProposalFactualSupport": {
            "overall": dict(raw_support_counts),
            "byGuardOutcome": {guard: dict(counts) for guard, counts in sorted(raw_support_by_guard.items())},
            "generationErrorsNotAudited": sum(not row.get("scoreable") for row in audit_key_by_id.values()),
        },
    }

    output_dir.mkdir(parents=True)
    write_matrix(output_dir / "before.csv", resume_ids, job_ids, before)
    write_matrix(output_dir / "after.csv", resume_ids, job_ids, after)
    write_matrix(output_dir / "delta.csv", resume_ids, job_ids, delta)
    summary = {
        "schemaVersion": 1,
        "generatorRun": str(run_path),
        "ratingsFile": str(ratings_path),
        "rawAuditRatingsFile": str(raw_audit_ratings_path),
        "counts": counts,
        "matrixNotes": "Scores are ordinal ATS-simulation ratings. Delta is after minus before; blank cells mean a generation error prevented scoring. Final-resume factual support is derived from the independent raw-proposal audit and guard outcome. The ATS evaluator received the source only as the baseline candidate, with no separate source copy or factuality labels.",
    }
    (output_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Validated {len(score_by_id)} ATS ratings; wrote before.csv, after.csv, delta.csv, summary.json to {output_dir}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("answer_key", type=Path)
    parser.add_argument("ratings_json", type=Path, help="Combined {\"ratings\":[...]} file returned by evaluators")
    parser.add_argument("raw_audit_key", type=Path)
    parser.add_argument("raw_audit_ratings_json", type=Path, help="Combined {\"audits\":[...]} file returned by separate raw-proposal auditors")
    parser.add_argument("output_dir", type=Path)
    args = parser.parse_args()
    try:
        summarize(
            args.generation_run,
            args.answer_key,
            args.ratings_json,
            args.raw_audit_key,
            args.raw_audit_ratings_json,
            args.output_dir,
        )
    except (ValueError, KeyError, TypeError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
