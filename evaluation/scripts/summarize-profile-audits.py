#!/usr/bin/env python3
"""Validate per-resume factuality audits for a profile benchmark."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any


SUPPORT = {"supported", "unsupported", "unclear"}


def load(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc


def summarize(run_path: Path, key_path: Path, audits_dir: Path, output_dir: Path) -> None:
    run = load(run_path)
    key = load(key_path)
    run_hash = hashlib.sha256(run_path.read_bytes()).hexdigest()
    if key.get("generationRunSHA256") != run_hash:
        raise ValueError("Raw-audit key was prepared from a different generation run.")
    key_rows = key.get("audits")
    if not isinstance(key_rows, list) or len(key_rows) != 50:
        raise ValueError("Expected 50 raw-proposal audit key rows.")
    key_by_id: dict[str, dict[str, Any]] = {}
    for row in key_rows:
        audit_id = row.get("auditID")
        if not isinstance(audit_id, str) or audit_id in key_by_id:
            raise ValueError("Missing or duplicate auditID in key.")
        if row.get("scoreable") is not True:
            raise ValueError("This run expects an audit for every proposal.")
        key_by_id[audit_id] = row

    audits: dict[str, dict[str, Any]] = {}
    for path in sorted(audits_dir.glob("resume-*.json")):
        document = load(path)
        rows = document.get("audits") if isinstance(document, dict) else None
        if not isinstance(rows, list) or len(rows) != 5:
            raise ValueError(f"{path} must contain five audits.")
        for row in rows:
            audit_id = row.get("auditID")
            if audit_id not in key_by_id:
                raise ValueError(f"Unknown auditID: {audit_id}")
            if audit_id in audits:
                raise ValueError(f"Duplicate audit result: {audit_id}")
            if row.get("factualSupport") not in SUPPORT:
                raise ValueError(f"Invalid factualSupport for {audit_id}")
            if not isinstance(row.get("factualEvidence"), str):
                raise ValueError(f"Missing factualEvidence for {audit_id}")
            claims = row.get("unsupportedClaims")
            if not isinstance(claims, list) or not all(isinstance(claim, str) for claim in claims):
                raise ValueError(f"Invalid unsupportedClaims for {audit_id}")
            audits[audit_id] = row
    if set(audits) != set(key_by_id):
        raise ValueError(f"Expected 50 audits; found {len(audits)}.")

    if output_dir.exists():
        raise ValueError(f"Output directory already exists: {output_dir}")
    output_dir.mkdir(parents=True)
    combined = {"schemaVersion": 1, "generationRunSHA256": run_hash, "audits": list(audits.values())}
    (output_dir / "combined-raw-audits.json").write_text(
        json.dumps(combined, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    overall = Counter(row["factualSupport"] for row in audits.values())
    by_resume: dict[str, Counter[str]] = defaultdict(Counter)
    ids_by_label: dict[str, list[str]] = defaultdict(list)
    for audit_id, row in audits.items():
        resume = key_by_id[audit_id]["resumeID"]
        label = row["factualSupport"]
        by_resume[resume][label] += 1
        if label != "supported":
            ids_by_label[label].append(audit_id)
    summary = {
        "schemaVersion": 1,
        "generationRun": str(run_path),
        "auditKey": str(key_path),
        "ratingsDirectory": str(audits_dir),
        "proposalCount": len(audits),
        "supportCounts": dict(overall),
        "supportByResume": {resume: dict(counts) for resume, counts in sorted(by_resume.items())},
        "reviewRequiredAuditIDs": {label: sorted(ids) for label, ids in sorted(ids_by_label.items())},
        "interpretation": "These separate model audits compare each raw proposal with its source resume. They do not measure job relevance or prove semantic correctness. A person must review each unsupported or unclear label and a random sample of supported labels.",
    }
    (output_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Validated {len(audits)} factuality audits; wrote combined results and counts to {output_dir}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("audit_key", type=Path)
    parser.add_argument("audits_directory", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    try:
        summarize(args.generation_run, args.audit_key, args.audits_directory, args.output_directory)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
