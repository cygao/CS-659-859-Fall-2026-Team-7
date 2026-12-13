#!/usr/bin/env python3
"""Validate and summarize blinded ratings for the full evidence-ID benchmark."""
from __future__ import annotations
import argparse, csv, hashlib, json, statistics, sys
from collections import Counter
from pathlib import Path
from typing import Any

CONDITIONS = ("original", "selected", "control", "duplicate_original")

def load(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc

def write_json(path: Path, payload: Any) -> None:
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

def summarize(variants_path: Path, key_path: Path, ratings_dir: Path, output_dir: Path) -> None:
    if output_dir.exists():
        raise ValueError("Output directory must be new.")
    variants_doc = load(variants_path)
    key_doc = load(key_path)
    variants = variants_doc.get("records")
    key_rows = key_doc.get("ratings")
    if not isinstance(variants, list) or len(variants) != 50:
        raise ValueError("Expected 50 variant records.")
    if key_doc.get("variantRunSHA256") != hashlib.sha256(variants_path.read_bytes()).hexdigest():
        raise ValueError("Answer key does not match the variants file.")
    if not isinstance(key_rows, list) or len(key_rows) != 200:
        raise ValueError("Expected 200 blinded ratings in the answer key.")
    key_by_id = {}
    expected_conditions = set()
    for row in key_rows:
        cid = row.get("candidateID")
        pair = (row.get("resumeID"), row.get("jobID"))
        condition = row.get("condition")
        key = (*pair, condition)
        if not isinstance(cid, str) or cid in key_by_id or condition not in CONDITIONS or key in expected_conditions:
            raise ValueError("The answer key has a duplicate or invalid row.")
        key_by_id[cid] = row
        expected_conditions.add(key)
    expected = {(f"resume-{i:03d}", f"job-{j:03d}", c)
                for i in range(1, 11) for j in range(1, 6) for c in CONDITIONS}
    if expected_conditions != expected:
        raise ValueError("The answer key does not cover every pair and condition.")
    ratings = {}
    for path in sorted(ratings_dir.glob("resume-*.json")):
        doc = load(path)
        rows = doc.get("ratings") if isinstance(doc, dict) else None
        if not isinstance(rows, list):
            raise ValueError(f"{path} must contain a ratings array.")
        for row in rows:
            cid = row.get("candidateID")
            if cid not in key_by_id or cid in ratings:
                raise ValueError(f"Unknown or duplicate candidate ID: {cid}")
            score = row.get("matchScore")
            if not isinstance(score, int) or isinstance(score, bool) or not 1 <= score <= 5:
                raise ValueError(f"Invalid score for {cid}")
            for field in ("matchReason", "evidenceSnippets", "missingCriteria", "parsingConcerns"):
                if field not in row:
                    raise ValueError(f"Missing {field} for {cid}")
            ratings[cid] = row
    if set(ratings) != set(key_by_id):
        raise ValueError(f"Expected 200 ratings, found {len(ratings)}.")
    score_map = {(row["resumeID"], row["jobID"], row["condition"]): ratings[cid]["matchScore"]
                 for cid, row in key_by_id.items()}
    variant_by_pair = {(row["resumeID"], row["jobID"]): row for row in variants}
    output_dir.mkdir(parents=True)
    matrix = []
    rater_rows = []
    changes = Counter()
    duplicate_disagreements = []
    for i in range(1, 11):
        resume_id = f"resume-{i:03d}"
        batch_scores = []
        for j in range(1, 6):
            job_id = f"job-{j:03d}"
            scores = {condition: score_map[(resume_id, job_id, condition)] for condition in CONDITIONS}
            row = {"resumeID": resume_id, "jobID": job_id, **scores,
                   "delta_selected": scores["selected"] - scores["original"],
                   "delta_control": scores["control"] - scores["original"],
                   "delta_selected_vs_control": scores["selected"] - scores["control"],
                   "duplicate_baseline_delta": scores["duplicate_original"] - scores["original"]}
            matrix.append(row)
            data = variant_by_pair[(resume_id, job_id)]
            changes["selected_up" if row["delta_selected"] > 0 else "selected_down" if row["delta_selected"] < 0 else "selected_same"] += 1
            changes["targeted_beats_control" if row["delta_selected_vs_control"] > 0 else "targeted_below_control" if row["delta_selected_vs_control"] < 0 else "targeted_ties_control"] += 1
            if row["duplicate_baseline_delta"] != 0:
                duplicate_disagreements.append({"resumeID": resume_id, "jobID": job_id,
                                                "original": scores["original"],
                                                "duplicate": scores["duplicate_original"]})
            batch_scores.extend(scores.values())
        rater_rows.append({"resumeID": resume_id, "candidateCount": 20,
                           "scoreRange": [min(batch_scores), max(batch_scores)]})
    fields = list(matrix[0])
    with (output_dir / "score-matrix.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(matrix)
    term_deltas = [row["selectedMinusControlMatchedTerms"] for row in variants]
    summary = {
        "schemaVersion": 1,
        "variantRun": str(variants_path),
        "answerKey": str(key_path),
        "ratingsDirectory": str(ratings_dir),
        "pairCount": 50,
        "ratingCount": 200,
        "evaluatorCount": 10,
        "meanScoreByCondition": {
            condition: statistics.mean(score_map[(r, j, condition)]
                                       for r in [f"resume-{i:03d}" for i in range(1, 11)]
                                       for j in [f"job-{k:03d}" for k in range(1, 6)])
            for condition in CONDITIONS
        },
        "selectedScoreChanges": {k: changes[k] for k in ("selected_up", "selected_same", "selected_down")},
        "selectedVersusControl": {k: changes[k] for k in ("targeted_beats_control", "targeted_ties_control", "targeted_below_control")},
        "duplicateBaselineDisagreements": duplicate_disagreements,
        "duplicateBaselineAgreementRate": (50 - len(duplicate_disagreements)) / 50,
        "keywordDiagnostic": {
            "meanMatchedTermsSelected": statistics.mean(row["selectedKeywordDiagnostic"]["matchedTermCount"] for row in variants),
            "meanMatchedTermsControl": statistics.mean(row["controlKeywordDiagnostic"]["matchedTermCount"] for row in variants),
            "pairsSelectedHigher": sum(x > 0 for x in term_deltas),
            "pairsTied": sum(x == 0 for x in term_deltas),
            "pairsSelectedLower": sum(x < 0 for x in term_deltas),
        },
        "raters": rater_rows,
        "interpretation": "Exploratory results on synthetic resumes. The evaluator gives ordinal model judgments, not real ATS results or hiring outcomes. The keyword diagnostic uses exact token overlap only; it does not measure semantic relevance.",
    }
    write_json(output_dir / "summary.json", summary)
    write_json(output_dir / "combined-ratings.json", {"ratings": list(ratings.values())})
    print(f"Validated all 200 ratings and wrote matrices to {output_dir}.")

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variants", type=Path)
    parser.add_argument("answer_key", type=Path)
    parser.add_argument("ratings", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        summarize(args.variants, args.answer_key, args.ratings, args.output)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
