#!/usr/bin/env python3
"""Validate ratings and source audits for the ten-pair evidence-ID pilot."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import statistics
import sys
from collections import Counter
from pathlib import Path
from typing import Any


CONDITIONS = ("before", "raw", "app_visible", "duplicate_before")
SUPPORT = {"supported", "unsupported", "unclear"}


def load(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc


def write_csv(path: Path, rows: list[dict[str, Any]], fields: list[str]) -> None:
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def summarize(run_path: Path, ats_key_path: Path, ratings_dir: Path, audit_key_path: Path,
              audits_dir: Path, output_dir: Path) -> None:
    run = load(run_path)
    ats_key = load(ats_key_path)
    audit_key = load(audit_key_path)
    run_hash = hashlib.sha256(run_path.read_bytes()).hexdigest()
    if ats_key.get("generationRunSHA256") != run_hash or audit_key.get("generationRunSHA256") != run_hash:
        raise ValueError("One or both answer keys use a different generation run.")
    records = run.get("records")
    ats_rows = ats_key.get("ratings")
    audit_rows = audit_key.get("audits")
    if not isinstance(records, list) or len(records) != 10:
        raise ValueError("Expected ten generation records.")
    if not isinstance(ats_rows, list) or len(ats_rows) != 40:
        raise ValueError("Expected 40 ATS answer-key entries.")
    if not isinstance(audit_rows, list) or len(audit_rows) != 10:
        raise ValueError("Expected ten source-audit answer-key entries.")

    run_by_pair = {(row["resumeID"], row["jobID"]): row for row in records}
    if len(run_by_pair) != 10 or any(row.get("error") for row in records):
        raise ValueError("The pilot must have ten unique pairs and no generation errors.")

    ats_by_id: dict[str, dict[str, Any]] = {}
    conditions: set[tuple[str, str, str]] = set()
    for row in ats_rows:
        cid = row.get("candidateID")
        key = (row.get("resumeID"), row.get("jobID"), row.get("condition"))
        if not isinstance(cid, str) or cid in ats_by_id or key in conditions:
            raise ValueError("Missing or duplicate ATS candidate ID or condition.")
        if row.get("condition") not in CONDITIONS or row.get("scoreable") is not True:
            raise ValueError(f"Unexpected ATS condition or unscoreable candidate: {key}")
        ats_by_id[cid] = row
        conditions.add(key)
    expected_conditions = {(r, j, c) for r, j in run_by_pair for c in CONDITIONS}
    if conditions != expected_conditions:
        raise ValueError("ATS key must map every pair to four conditions.")

    ratings: dict[str, dict[str, Any]] = {}
    for path in sorted(ratings_dir.glob("resume-*.json")):
        doc = load(path)
        rows = doc.get("ratings") if isinstance(doc, dict) else None
        if not isinstance(rows, list):
            raise ValueError(f"{path} must contain a ratings array.")
        for row in rows:
            cid = row.get("candidateID")
            if cid not in ats_by_id or cid in ratings:
                raise ValueError(f"Unknown or duplicate ATS rating: {cid}")
            score = row.get("matchScore")
            if not isinstance(score, int) or isinstance(score, bool) or not 1 <= score <= 5:
                raise ValueError(f"Invalid score for {cid}")
            for field in ("matchReason", "evidenceSnippets", "missingCriteria", "parsingConcerns"):
                if field not in row:
                    raise ValueError(f"Missing {field} for {cid}")
            ratings[cid] = row
    if set(ratings) != set(ats_by_id):
        raise ValueError(f"Expected {len(ats_by_id)} ATS ratings; found {len(ratings)}.")

    audit_key_by_id: dict[str, dict[str, Any]] = {}
    for row in audit_rows:
        aid = row.get("auditID")
        if not isinstance(aid, str) or aid in audit_key_by_id or row.get("scoreable") is not True:
            raise ValueError("Missing, duplicate, or unscoreable audit key entry.")
        audit_key_by_id[aid] = row
    audits: dict[str, dict[str, Any]] = {}
    for path in sorted(audits_dir.glob("resume-*.json")):
        doc = load(path)
        rows = doc.get("audits") if isinstance(doc, dict) else None
        if not isinstance(rows, list):
            raise ValueError(f"{path} must contain an audits array.")
        for row in rows:
            aid = row.get("auditID")
            if aid not in audit_key_by_id or aid in audits:
                raise ValueError(f"Unknown or duplicate audit rating: {aid}")
            if row.get("factualSupport") not in SUPPORT or not isinstance(row.get("factualEvidence"), str):
                raise ValueError(f"Invalid support result for {aid}")
            if not isinstance(row.get("unsupportedClaims"), list):
                raise ValueError(f"Invalid unsupportedClaims for {aid}")
            audits[aid] = row
    if set(audits) != set(audit_key_by_id):
        raise ValueError(f"Expected {len(audit_key_by_id)} source audits; found {len(audits)}.")

    score_by_pair_condition = {
        (ats_by_id[cid]["resumeID"], ats_by_id[cid]["jobID"], ats_by_id[cid]["condition"]): rating["matchScore"]
        for cid, rating in ratings.items()
    }
    output_dir.mkdir(parents=True, exist_ok=False)
    matrix_rows = []
    changes = Counter()
    duplicate_diffs = []
    for resume_id, job_id in sorted(run_by_pair):
        row = {"resumeID": resume_id, "jobID": job_id}
        for condition in CONDITIONS:
            row[condition] = score_by_pair_condition[(resume_id, job_id, condition)]
        row["delta_raw"] = row["raw"] - row["before"]
        row["delta_app_visible"] = row["app_visible"] - row["before"]
        row["duplicate_delta"] = row["duplicate_before"] - row["before"]
        matrix_rows.append(row)
        for name in ("delta_raw", "delta_app_visible"):
            value = row[name]
            changes[(name, "increased" if value > 0 else "decreased" if value < 0 else "unchanged")] += 1
        if row["duplicate_delta"] != 0:
            duplicate_diffs.append({"resumeID": resume_id, "jobID": job_id,
                                    "before": row["before"], "duplicate_before": row["duplicate_before"]})
    write_csv(output_dir / "score-matrix.csv", matrix_rows, list(matrix_rows[0]))

    audit_counts = Counter(row["factualSupport"] for row in audits.values())
    by_resume_audit: dict[str, Counter[str]] = {}
    for aid, audit in audits.items():
        resume_id = audit_key_by_id[aid]["resumeID"]
        by_resume_audit.setdefault(resume_id, Counter())[audit["factualSupport"]] += 1
    invalid_selection = [
        {"resumeID": row["resumeID"], "jobID": row["jobID"], "modelReturnedIDs": row.get("modelReturnedIDs")}
        for row in records if row.get("selectionValid") is False
    ]
    selected_count = sum(bool(row.get("selectedIDs")) for row in records)
    summary = {
        "schemaVersion": 1,
        "generationRun": str(run_path),
        "atsRatings": str(ratings_dir),
        "sourceAudits": str(audits_dir),
        "pairCount": 10,
        "generationErrors": 0,
        "validSelectionCount": sum(row.get("selectionValid") is True for row in records),
        "pairsWithAtLeastOneSelection": selected_count,
        "invalidSelections": invalid_selection,
        "meanScoreByCondition": {
            condition: statistics.mean(row[condition] for row in matrix_rows)
            for condition in CONDITIONS
        },
        "scoreChanges": {
            condition: {
                label: changes[(f"delta_{condition}", label)]
                for label in ("increased", "unchanged", "decreased")
            }
            for condition in ("raw", "app_visible")
        },
        "duplicateBaselineDisagreements": duplicate_diffs,
        "duplicateBaselineAgreementRate": (10 - len(duplicate_diffs)) / 10,
        "sourceSupport": {
            "overall": dict(audit_counts),
            "byResume": {resume: dict(counts) for resume, counts in sorted(by_resume_audit.items())},
        },
        "interpretation": "Exploratory results from ten synthetic resume-job pairs. A separate evaluator scored each resume. The duplicate-baseline condition estimates rating consistency. These scores do not represent a real ATS or hiring outcome.",
    }
    (output_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (output_dir / "combined-ratings.json").write_text(
        json.dumps({"ratings": list(ratings.values())}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (output_dir / "combined-audits.json").write_text(
        json.dumps({"audits": list(audits.values())}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Validated 40 ATS ratings and 10 source audits; wrote results to {output_dir}.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("ats_answer_key", type=Path)
    parser.add_argument("ratings_directory", type=Path)
    parser.add_argument("audit_answer_key", type=Path)
    parser.add_argument("audits_directory", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    try:
        summarize(args.generation_run, args.ats_answer_key, args.ratings_directory,
                  args.audit_answer_key, args.audits_directory, args.output_directory)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
