#!/usr/bin/env python3
"""Validate blinded ratings and write matrices for a three-condition profile run."""

from __future__ import annotations

import argparse
import csv
import json
import statistics
import sys
from collections import Counter
from pathlib import Path
from typing import Any


CONDITIONS = ("before", "raw", "app_visible")


def load(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc


def matrix(path: Path, resumes: list[str], jobs: list[str], scores: dict[tuple[str, str], int]) -> None:
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["resumeID", *jobs])
        for resume in resumes:
            writer.writerow([resume, *[scores.get((resume, job), "") for job in jobs]])


def summarize(run_path: Path, key_path: Path, ratings_dir: Path, output: Path) -> None:
    run = load(run_path)
    key = load(key_path)
    run_rows = run.get("records")
    key_rows = key.get("ratings")
    if not isinstance(run_rows, list) or len(run_rows) != 50:
        raise ValueError("Expected exactly 50 generated resume-job pairs.")
    if not isinstance(key_rows, list) or len(key_rows) != 150:
        raise ValueError("Expected 150 answer-key rows: 50 pairs in three conditions.")
    run_by_pair = {(row["resumeID"], row["jobID"]): row for row in run_rows}
    if len(run_by_pair) != 50:
        raise ValueError("Generation run has duplicate pair keys.")

    key_by_id: dict[str, dict[str, Any]] = {}
    seen: set[tuple[str, str, str]] = set()
    for row in key_rows:
        candidate_id = row.get("candidateID")
        condition = row.get("condition")
        pair_condition = (row.get("resumeID"), row.get("jobID"), condition)
        if not isinstance(candidate_id, str) or candidate_id in key_by_id:
            raise ValueError("Answer key has a missing or duplicate candidate ID.")
        if condition not in CONDITIONS or pair_condition in seen:
            raise ValueError(f"Invalid or duplicate condition row: {pair_condition}")
        if row.get("scoreable") is not True:
            raise ValueError("All full-run candidates must be scoreable; retain model errors separately.")
        key_by_id[candidate_id] = row
        seen.add(pair_condition)
    expected = {(r, j, c) for r, j in run_by_pair for c in CONDITIONS}
    if seen != expected:
        raise ValueError("Answer key does not map every pair to all three conditions.")

    ratings: dict[str, dict[str, Any]] = {}
    missing_parsing_concerns: list[str] = []
    for path in sorted(ratings_dir.glob("resume-*.json")):
        doc = load(path)
        rows = doc.get("ratings") if isinstance(doc, dict) else None
        if not isinstance(rows, list):
            raise ValueError(f"{path} must contain a ratings array.")
        for row in rows:
            candidate_id = row.get("candidateID")
            score = row.get("matchScore")
            if candidate_id not in key_by_id:
                raise ValueError(f"Unknown candidateID: {candidate_id}")
            if candidate_id in ratings:
                raise ValueError(f"Duplicate rating: {candidate_id}")
            if not isinstance(score, int) or isinstance(score, bool) or not 1 <= score <= 5:
                raise ValueError(f"Invalid matchScore for {candidate_id}")
            for field in ("matchReason", "evidenceSnippets", "missingCriteria"):
                if field not in row:
                    raise ValueError(f"Missing {field} for {candidate_id}")
            if "parsingConcerns" not in row:
                missing_parsing_concerns.append(candidate_id)
                row = {**row, "parsingConcerns": []}
            if not isinstance(row["parsingConcerns"], list) or not all(isinstance(value, str) for value in row["parsingConcerns"]):
                raise ValueError(f"Invalid parsingConcerns for {candidate_id}")
            ratings[candidate_id] = row
    expected_ids = set(key_by_id)
    if set(ratings) != expected_ids:
        raise ValueError(f"Ratings incomplete: expected {len(expected_ids)}, found {len(ratings)}.")

    resumes = sorted({row["resumeID"] for row in key_rows})
    jobs = sorted({row["jobID"] for row in key_rows})
    if len(resumes) != 10 or len(jobs) != 5:
        raise ValueError("Expected 10 resumes and five jobs.")
    scores: dict[tuple[str, str, str], int] = {}
    for candidate_id, row in key_by_id.items():
        scores[(row["resumeID"], row["jobID"], row["condition"])] = ratings[candidate_id]["matchScore"]

    if output.exists():
        raise ValueError(f"Output directory already exists: {output}")
    output.mkdir(parents=True)
    for condition in CONDITIONS:
        values = {(r, j): scores[(r, j, condition)] for r in resumes for j in jobs}
        matrix(output / f"{condition}.csv", resumes, jobs, values)
    delta_summaries: dict[str, Any] = {}
    for condition in ("raw", "app_visible"):
        values = {(r, j): scores[(r, j, condition)] - scores[(r, j, "before")] for r in resumes for j in jobs}
        matrix(output / f"delta-{condition}-vs-before.csv", resumes, jobs, values)
        distribution = Counter(values.values())
        delta_summaries[condition] = {
            "increased": distribution.get(1, 0) + distribution.get(2, 0) + distribution.get(3, 0) + distribution.get(4, 0),
            "unchanged": distribution.get(0, 0),
            "decreased": sum(count for delta, count in distribution.items() if delta < 0),
            "meanDelta": statistics.mean(values.values()),
            "meanByResume": {
                resume: statistics.mean(values[(resume, job)] for job in jobs) for resume in resumes
            },
            "meanByJob": {job: statistics.mean(values[(resume, job)] for resume in resumes) for job in jobs},
        }

    means = {condition: statistics.mean(scores[(r, j, condition)] for r in resumes for j in jobs) for condition in CONDITIONS}
    identical_visible_pairs = [
        (resume, job)
        for (resume, job), row in run_by_pair.items()
        if row.get("originalResume") == row.get("appVisibleResume")
    ]
    identical_score_disagreements = [
        {
            "resumeID": resume,
            "jobID": job,
            "before": scores[(resume, job, "before")],
            "app_visible": scores[(resume, job, "app_visible")],
        }
        for resume, job in identical_visible_pairs
        if scores[(resume, job, "before")] != scores[(resume, job, "app_visible")]
    ]
    summary = {
        "schemaVersion": 1,
        "generatorRun": str(run_path),
        "answerKey": str(key_path),
        "ratingsDirectory": str(ratings_dir),
        "pairCount": 50,
        "ratingCount": len(ratings),
        "generationErrors": sum(bool(row.get("error")) for row in run_rows),
        "guardBlocked": sum(row.get("guardOutcome") == "blocked" for row in run_rows),
        "rawTextChanged": sum(row.get("rawProposal") != row.get("originalText") for row in run_rows),
        "appVisibleTextChanged": sum(row.get("appVisibleText") != row.get("originalText") for row in run_rows),
        "identicalBeforeAndAppVisibleResumes": len(identical_visible_pairs),
        "identicalResumeScoreDisagreements": identical_score_disagreements,
        "ratingsMissingParsingConcerns": missing_parsing_concerns,
        "meanScoreByCondition": means,
        "deltasVsBefore": delta_summaries,
        "interpretation": "Exploratory ordinal ratings from one blinded Luna evaluator per resume. The 50 pairs share 10 resumes and are not independent observations. Raw text is an experimental condition; app-visible text is the guarded output.",
    }
    (output / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Validated {len(ratings)} ratings across {len(resumes)} resumes and {len(jobs)} jobs; wrote matrices to {output}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("answer_key", type=Path)
    parser.add_argument("ratings_directory", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    try:
        summarize(args.generation_run, args.answer_key, args.ratings_directory, args.output_directory)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
