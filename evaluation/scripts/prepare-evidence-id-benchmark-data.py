#!/usr/bin/env python3
"""Expand the reviewed evidence catalog to the complete 10 by 5 design."""
from __future__ import annotations
import argparse, hashlib, json
from pathlib import Path


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path: Path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resume_dataset", type=Path)
    parser.add_argument("job_dataset", type=Path)
    parser.add_argument("pilot_pairs", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        raise SystemExit("Output file must be new.")
    resumes = read(args.resume_dataset)["resumes"]
    jobs = read(args.job_dataset)["jobs"]
    pilot = read(args.pilot_pairs)
    by_resume = {row["resumeID"]: row for row in pilot["pairs"]}
    if len(resumes) != 10 or len(jobs) != 5 or set(by_resume) != {r["id"] for r in resumes}:
        raise SystemExit("Expected ten resumes, five jobs, and one pilot catalog per resume.")
    pairs = []
    for resume in resumes:
        template = by_resume[resume["id"]]
        for job in jobs:
            pairs.append({
                "resumeID": resume["id"],
                "jobID": job["id"],
                "targetProfile": template["targetProfile"],
                "selectionReason": "Choose source evidence that directly supports this job context.",
                "candidates": template["candidates"],
            })
            for candidate in template["candidates"]:
                if candidate["sourceContext"] not in resume["full_text"] or candidate["sourceQuote"] not in resume["full_text"]:
                    raise SystemExit(f"Evidence is not in source resume {resume['id']}: {candidate['id']}")
    payload = {
        "schemaVersion": 1,
        "study": "Evidence-ID selection over the complete synthetic resume-job matrix",
        "promptVersion": "evidence_id_selection_v2",
        "selectionMethod": "The model returns up to two IDs from a fixed, source-checked evidence catalog. Code assembles selected source text.",
        "sourceDatasets": {
            "resumesSHA256": hashlib.sha256(args.resume_dataset.read_bytes()).hexdigest(),
            "jobsSHA256": hashlib.sha256(args.job_dataset.read_bytes()).hexdigest(),
            "pilotCatalogSHA256": hashlib.sha256(args.pilot_pairs.read_bytes()).hexdigest(),
        },
        "pairs": pairs,
    }
    write(args.output, payload)
    print(f"Wrote {len(pairs)} pairs with {sum(len(p['candidates']) for p in pairs)} evidence candidates.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
