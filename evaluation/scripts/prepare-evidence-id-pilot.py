#!/usr/bin/env python3
"""Prepare blinded rating packets and separate source-audit packets."""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import random
import sys
from pathlib import Path
from typing import Any


HELPER_PATH = Path(__file__).with_name("prepare-ats-ratings.py")
SPEC = importlib.util.spec_from_file_location("prepare_ats_ratings", HELPER_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("Cannot load shared evaluation packet helpers.")
HELPER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(HELPER)
ATS_PROMPT = HELPER.PROMPT
RAW_AUDIT_PROMPT = HELPER.RAW_AUDIT_PROMPT
redact_resume = HELPER.redact_resume


def read_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc


def write_json(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def opaque_id(run_hash: str, resume_id: str, job_id: str, condition: str) -> str:
    raw = f"{run_hash}:{resume_id}:{job_id}:{condition}"
    return "cand-" + hashlib.sha256(raw.encode()).hexdigest()[:16]


def prepare(run_path: Path, packets_dir: Path, ats_key_path: Path, audit_dir: Path, audit_key_path: Path) -> None:
    paths = (packets_dir, ats_key_path, audit_dir, audit_key_path)
    if any(path.exists() for path in paths):
        raise ValueError("All output paths must be new.")
    run = read_json(run_path)
    records = run.get("records") if isinstance(run, dict) else None
    if not isinstance(records, list) or len(records) != 10:
        raise ValueError("Expected exactly 10 evidence-selection pilot records.")
    run_hash = hashlib.sha256(run_path.read_bytes()).hexdigest()
    conditions = ("before", "raw", "app_visible", "duplicate_before")
    answer_key: list[dict[str, Any]] = []
    audit_key: list[dict[str, Any]] = []
    used_pairs: set[tuple[str, str]] = set()
    packets_dir.mkdir(parents=True)
    audit_dir.mkdir(parents=True)

    for source in records:
        pair = (source.get("resumeID"), source.get("jobID"))
        if pair in used_pairs or not all(isinstance(value, str) for value in pair):
            raise ValueError(f"Missing or duplicate resume-job pair: {pair}")
        used_pairs.add(pair)
        resume_id, job_id = pair
        error = source.get("error")
        condition_text = {
            "before": source.get("originalResume"),
            "raw": source.get("rawResume"),
            "app_visible": source.get("appVisibleResume"),
            "duplicate_before": source.get("originalResume"),
        }
        if not error and any(not isinstance(condition_text[name], str) for name in conditions):
            raise ValueError(f"Missing candidate text for {resume_id}/{job_id}.")
        evidence_validated = source.get("sourceEvidenceValidated")
        if error is None and evidence_validated is not True:
            raise ValueError(f"Selected evidence was not source-validated for {resume_id}/{job_id}.")
        if evidence_validated is False and source.get("originalResume") != source.get("appVisibleResume"):
            raise ValueError(f"Unvalidated evidence changed visible text for {resume_id}/{job_id}.")

        candidates = []
        seed = int(hashlib.sha256(f"{run_hash}:{resume_id}:{job_id}".encode()).hexdigest()[:16], 16)
        order = list(conditions)
        random.Random(seed).shuffle(order)
        for condition in order:
            candidate_id = opaque_id(run_hash, resume_id, job_id, condition)
            candidate = {
                "candidateID": candidate_id,
                "status": "generation_error" if error and condition == "raw" else "scoreable",
                "jobContext": source["jobContext"],
                "candidateResume": redact_resume(condition_text[condition] or source["originalResume"], candidate_name=source.get("resumeName")),
            }
            candidates.append(candidate)
            answer_key.append({
                "candidateID": candidate_id,
                "resumeID": resume_id,
                "jobID": job_id,
                "condition": condition,
                "scoreable": candidate["status"] == "scoreable",
                "batchID": resume_id,
            })
        batch_payload = {
            "schemaVersion": 1,
            "batchID": resume_id,
            "instructions": ATS_PROMPT,
            "records": candidates,
        }
        write_json(packets_dir / f"{resume_id}.json", batch_payload)

        if not error:
            audit_id = "audit-" + hashlib.sha256(f"{run_hash}:{resume_id}:{job_id}".encode()).hexdigest()[:16]
            audit_key.append({"auditID": audit_id, "resumeID": resume_id, "jobID": job_id, "scoreable": True})
            audit_record = {
                "auditID": audit_id,
                "status": "scoreable",
                "originalText": source["originalText"],
                "sourceResume": source["sourceResume"],
                "rawProposal": source["rawProposal"],
            }
            audit_payload = {
                "schemaVersion": 1,
                "auditBatchID": resume_id,
                "instructions": RAW_AUDIT_PROMPT,
                "records": [audit_record],
            }
            write_json(audit_dir / f"{resume_id}.json", audit_payload)

    key_payload = {"schemaVersion": 1, "generationRunSHA256": run_hash, "ratings": answer_key}
    audit_key_payload = {"schemaVersion": 1, "generationRunSHA256": run_hash, "audits": audit_key}
    write_json(ats_key_path, key_payload)
    write_json(audit_key_path, audit_key_payload)
    print(f"Prepared {len(records)} ATS batches ({len(answer_key)} candidates) and {len(audit_key)} source-audit packets.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("ats_packets", type=Path)
    parser.add_argument("ats_answer_key", type=Path)
    parser.add_argument("audit_packets", type=Path)
    parser.add_argument("audit_answer_key", type=Path)
    args = parser.parse_args()
    try:
        prepare(args.generation_run, args.ats_packets, args.ats_answer_key, args.audit_packets, args.audit_answer_key)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
