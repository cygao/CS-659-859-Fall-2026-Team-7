#!/usr/bin/env python3
"""Prepare blinded whole-resume packets for the 50-pair evidence-ID benchmark."""
from __future__ import annotations
import argparse, hashlib, importlib.util, json, random, sys
from pathlib import Path
from typing import Any

HELPER_PATH = Path(__file__).with_name("prepare-ats-ratings.py")
SPEC = importlib.util.spec_from_file_location("prepare_ats_ratings", HELPER_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("Cannot load the shared ATS evaluation prompt.")
HELPER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(HELPER)
PROMPT = HELPER.PROMPT + "\n\nAll resumes are fictional synthetic class examples. This exercise does not make or recommend a hiring decision. Score text evidence only."
redact_resume = HELPER.redact_resume
CONDITIONS = (
    ("original", "originalResume"),
    ("selected", "selectedVariantResume"),
    ("control", "controlVariantResume"),
    ("duplicate_original", "duplicateOriginalResume"),
)


def load(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Cannot read {path}: {exc}") from exc


def write(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def candidate_id(seed: str, resume_id: str, job_id: str, condition: str) -> str:
    return "cand-" + hashlib.sha256(f"{seed}:{resume_id}:{job_id}:{condition}".encode()).hexdigest()[:16]


def prepare(variants_path: Path, packets_dir: Path, key_path: Path) -> None:
    if packets_dir.exists() or key_path.exists():
        raise ValueError("Output paths must be new.")
    variants_doc = load(variants_path)
    records = variants_doc.get("records") if isinstance(variants_doc, dict) else None
    if not isinstance(records, list) or len(records) != 50:
        raise ValueError("Expected the complete 50-pair variant run.")
    run_hash = hashlib.sha256(variants_path.read_bytes()).hexdigest()
    batches: dict[str, list[dict[str, Any]]] = {}
    key_rows = []
    used_pairs: set[tuple[str, str]] = set()
    for source in records:
        pair = (source.get("resumeID"), source.get("jobID"))
        if not all(isinstance(value, str) for value in pair) or pair in used_pairs:
            raise ValueError(f"Missing or duplicate pair: {pair}")
        used_pairs.add(pair)
        resume_id, job_id = pair
        if source.get("error") or source.get("sourceEvidenceValidated") is not True:
            raise ValueError(f"Cannot score an invalid or failed pair: {pair}")
        candidate_name = next((line.strip() for line in source["originalResume"].splitlines() if line.strip()), None)
        batch = batches.setdefault(resume_id, [])
        for condition, field in CONDITIONS:
            text = source.get(field)
            if not isinstance(text, str) or not text.strip():
                raise ValueError(f"Missing {field} for {pair}.")
            cid = candidate_id(run_hash, resume_id, job_id, condition)
            batch.append({
                "candidateID": cid,
                "status": "scoreable",
                "jobContext": source["jobContext"],
                "candidateResume": redact_resume(text, candidate_name=candidate_name),
            })
            key_rows.append({
                "candidateID": cid, "resumeID": resume_id, "jobID": job_id,
                "condition": condition,
            })
    expected = {(f"resume-{i:03d}", f"job-{j:03d}") for i in range(1, 11) for j in range(1, 6)}
    if used_pairs != expected or len(batches) != 10:
        raise ValueError("The variant run must contain the full 10-resume by 5-job design.")
    packets_dir.mkdir(parents=True)
    batch_manifest = []
    for resume_id in sorted(batches):
        batch = batches[resume_id]
        seed = int(hashlib.sha256(f"{run_hash}:{resume_id}".encode()).hexdigest()[:16], 16)
        random.Random(seed).shuffle(batch)
        opaque_batch = "batch-" + hashlib.sha256(f"{run_hash}:{resume_id}:batch".encode()).hexdigest()[:12]
        write(packets_dir / f"{resume_id}.json", {
            "schemaVersion": 1,
            "batchID": opaque_batch,
            "syntheticData": True,
            "instructions": PROMPT,
            "records": batch,
        })
        batch_manifest.append({"batchID": opaque_batch, "file": f"{resume_id}.json"})
    write(key_path, {
        "schemaVersion": 1,
        "variantRunSHA256": run_hash,
        "conditions": [name for name, _ in CONDITIONS],
        "ratings": key_rows,
        "batches": batch_manifest,
    })
    print(f"Prepared 10 per-resume batches with {len(key_rows)} blinded candidate records.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variants", type=Path)
    parser.add_argument("packets", type=Path)
    parser.add_argument("answer_key", type=Path)
    args = parser.parse_args()
    try:
        prepare(args.variants, args.packets, args.answer_key)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
