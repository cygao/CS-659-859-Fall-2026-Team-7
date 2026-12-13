#!/usr/bin/env python3
"""Prepare blinded profile-only packets for the extractive pilot."""

from __future__ import annotations

import argparse
import hashlib
import json
import random
from pathlib import Path


PROMPT = """This is a diagnostic of one resume profile field, not a whole-resume score or a real ATS result. Score only the explicit evidence in the supplied candidateProfile text against the supplied jobContext. Do not assume other resume sections contain more information. Do not infer skills or experience. Ignore writing polish except when it changes how clearly a stated qualification matches the job. Do not use the job title or employer as a proxy for fit.

Give each profile one ordinal match score:
1 = little explicit evidence for core requirements;
2 = a few related terms, with major gaps;
3 = credible evidence for some core requirements, with notable gaps;
4 = explicit evidence for most core requirements and relevant responsibilities;
5 = explicit evidence for nearly all core requirements and several responsibilities.

Use the same threshold for every profile. Cite the profile text for matched criteria and list important missing criteria. Assess each candidate independently. Do not compare or rank candidates against one another. Candidate order is randomized. Do not guess any hidden condition.

Return one JSON object and no markdown:
{"ratings":[{"candidateID":"...","matchScore":1,"matchReason":"...","evidenceSnippets":["..."],"missingCriteria":["..."],"parsingConcerns":[]}]

Rate every record with status scoreable. The supplied jobContext is the complete set of criteria for this rating."""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generative_run", type=Path)
    parser.add_argument("extractive_run", type=Path)
    parser.add_argument("packets_dir", type=Path)
    parser.add_argument("answer_key", type=Path)
    args = parser.parse_args()
    if args.packets_dir.exists() or args.answer_key.exists():
        raise SystemExit("Choose new output paths.")
    generative = json.loads(args.generative_run.read_text(encoding="utf-8"))
    extractive = json.loads(args.extractive_run.read_text(encoding="utf-8"))
    freeform_by_pair = {
        (r["resumeID"], r["jobID"]): r for r in generative["records"]
        if r.get("temperature") == 0.0
    }
    extractive_by_pair = {(r["resumeID"], r["jobID"]): r for r in extractive["records"]}
    if len(freeform_by_pair) != 10 or set(freeform_by_pair) != set(extractive_by_pair):
        raise SystemExit("Expected the same 10 pairs in both runs.")

    combined_hash = hashlib.sha256(args.generative_run.read_bytes() + args.extractive_run.read_bytes()).hexdigest()
    rng = random.Random(combined_hash)
    packets: dict[str, list[dict]] = {}
    key_rows: list[dict] = []
    for pair, gen in sorted(freeform_by_pair.items()):
        rid, jid = pair
        ext = extractive_by_pair[pair]
        packet_id = "packet-" + hashlib.sha256(f"{combined_hash}:{rid}".encode()).hexdigest()[:12]
        records = packets.setdefault(packet_id, [])
        cases = [
            ("before", gen["originalText"]),
            ("freeform_temperature_0_0", gen["rawProposal"]),
            ("extractive_validated", ext["proposedText"]),
        ]
        for condition, text in cases:
            candidate_id = "candidate-" + hashlib.sha256(f"{combined_hash}:{rid}:{jid}:{condition}".encode()).hexdigest()[:16]
            records.append({"candidateID": candidate_id, "status": "scoreable", "jobContext": gen["jobContext"], "candidateProfile": text})
            key_rows.append({"candidateID": candidate_id, "resumeID": rid, "jobID": jid, "condition": condition, "packetID": packet_id})

    args.packets_dir.mkdir(parents=True)
    manifest = []
    for packet_id, records in sorted(packets.items()):
        rng.shuffle(records)
        filename = f"{packet_id}.json"
        (args.packets_dir / filename).write_text(json.dumps({
            "schemaVersion": 1, "packetID": packet_id, "ratingScope": "profile-only diagnostic",
            "instructions": PROMPT, "records": records,
        }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        manifest.append({"packetID": packet_id, "file": filename})

    args.answer_key.parent.mkdir(parents=True, exist_ok=True)
    args.answer_key.write_text(json.dumps({
        "schemaVersion": 1,
        "generativeRunSHA256": hashlib.sha256(args.generative_run.read_bytes()).hexdigest(),
        "extractiveRunSHA256": hashlib.sha256(args.extractive_run.read_bytes()).hexdigest(),
        "ratings": key_rows, "packets": manifest,
    }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Prepared {len(manifest)} blinded packets with 30 candidate profiles.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
