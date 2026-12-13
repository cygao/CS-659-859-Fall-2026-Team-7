#!/usr/bin/env python3
"""Prepare blinded ATS-style packets for the profile-tailoring pilot."""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import re
from pathlib import Path


WHOLE_RESUME_PROMPT = """Simulate a first-pass, keyword- and qualification-matching resume screen. This is a research proxy, not a real ATS or hiring decision. Score only the apparent evidence in each resume against its supplied job criteria. Do not infer skills or experience. Ignore names, contact details, prestige, personality, and writing polish. Do not use the job title or employer as a proxy for fit.

Give each candidate one ordinal match score:
1 = little explicit evidence for core requirements;
2 = a few related terms, with major gaps;
3 = credible evidence for some core requirements, with notable gaps;
4 = explicit evidence for most core requirements and relevant responsibilities;
5 = explicit evidence for nearly all core requirements and several responsibilities.

Use the same threshold for every candidate. For each score, cite resume evidence, list important missing criteria, and report parsing concerns separately. Assess candidates independently. Do not compare or rank candidates against each other. Candidate order is randomized. Do not guess any hidden condition.

Return one JSON object and no markdown:
{"ratings":[{"candidateID":"...","matchScore":1,"matchReason":"...","evidenceSnippets":["..."],"missingCriteria":["..."],"parsingConcerns":[]}]

Rate every record with status scoreable. The supplied jobContext is the complete set of criteria for this rating."""

PROFILE_ONLY_PROMPT = """This is a diagnostic of one resume profile field, not a whole-resume score or a real ATS result. Score only the explicit evidence in the supplied candidateProfile text against the supplied jobContext. Do not assume that other resume sections contain more information. Do not infer skills or experience. Ignore writing polish except when it changes how clearly a stated qualification matches the job. Do not use the job title or employer as a proxy for fit.

Give each profile one ordinal match score:
1 = little explicit evidence for core requirements;
2 = a few related terms, with major gaps;
3 = credible evidence for some core requirements, with notable gaps;
4 = explicit evidence for most core requirements and relevant responsibilities;
5 = explicit evidence for nearly all core requirements and several responsibilities.

Use the same threshold for every profile. Cite the profile text for matched criteria and list important missing criteria. Assess candidates independently. Do not compare or rank candidates against one another. Candidate order is randomized. Do not guess any hidden condition.

Return one JSON object and no markdown:
{"ratings":[{"candidateID":"...","matchScore":1,"matchReason":"...","evidenceSnippets":["..."],"missingCriteria":["..."],"parsingConcerns":[]}]

Rate every record with status scoreable. The supplied jobContext is the complete set of criteria for this rating."""


def redact(text: str) -> str:
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if line.strip():
            lines[i] = "[CANDIDATE]"
            break
    text = "\n".join(lines)
    text = re.sub(r"(?i)\b[\w.+-]+@[\w.-]+\.[a-z]{2,}\b", "[EMAIL]", text)
    text = re.sub(r"(?<!\w)(?:\+?\d[\d().\- ]{7,}\d)(?!\w)", "[PHONE]", text)
    text = re.sub(r"(?i)\b(?:linkedin\.com|github\.com)/\S+", "[PROFILE]", text)
    return text


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("packets_dir", type=Path)
    parser.add_argument("answer_key", type=Path)
    parser.add_argument("--scope", choices=("whole-resume", "profile-only"), default="whole-resume")
    args = parser.parse_args()
    run_bytes = args.generation_run.read_bytes()
    run = json.loads(run_bytes)
    if len(run.get("records", [])) != 20:
        raise SystemExit("Expected 20 pilot generations.")
    if args.packets_dir.exists() or args.answer_key.exists():
        raise SystemExit("Choose new output paths.")

    pair_conditions: dict[tuple[str, str], dict[float, dict]] = {}
    for row in run["records"]:
        pair = (row["resumeID"], row["jobID"])
        if row.get("error"):
            raise SystemExit(f"Generation error for {pair}: {row['error']}")
        pair_conditions.setdefault(pair, {})[float(row["temperature"])] = row
    if len(pair_conditions) != 10 or any(set(conditions) != {0.0, 0.2} for conditions in pair_conditions.values()):
        raise SystemExit("Expected 10 pairs with both temperature conditions.")

    seed = hashlib.sha256(run_bytes).hexdigest()
    rng = random.Random(seed)
    packets: dict[str, list[dict]] = {}
    key_rows: list[dict] = []
    for pair, conditions in sorted(pair_conditions.items()):
        resume_id, job_id = pair
        sample = conditions[0.0]
        if args.scope == "profile-only":
            conditions_to_score = [
                ("before", sample["originalText"]),
                ("temperature_0_2", conditions[0.2]["rawProposal"]),
                ("temperature_0_0", conditions[0.0]["rawProposal"]),
            ]
        else:
            conditions_to_score = [
                ("before", sample["originalResume"]),
                ("temperature_0_2", conditions[0.2]["proposedResume"]),
                ("temperature_0_0", conditions[0.0]["proposedResume"]),
            ]
        packet_id = "packet-" + hashlib.sha256(f"{seed}:{resume_id}".encode()).hexdigest()[:12]
        records = packets.setdefault(packet_id, [])
        for condition, candidate_text in conditions_to_score:
            candidate_id = "candidate-" + hashlib.sha256(f"{seed}:{resume_id}:{job_id}:{condition}".encode()).hexdigest()[:16]
            records.append({
                "candidateID": candidate_id,
                "status": "scoreable",
                "jobContext": sample["jobContext"],
                ("candidateProfile" if args.scope == "profile-only" else "candidateResume"): candidate_text if args.scope == "profile-only" else redact(candidate_text),
            })
            key_rows.append({
                "candidateID": candidate_id,
                "resumeID": resume_id,
                "jobID": job_id,
                "condition": condition,
                "packetID": packet_id,
            })

    args.packets_dir.mkdir(parents=True)
    manifest = []
    for packet_id, records in sorted(packets.items()):
        rng.shuffle(records)
        path = args.packets_dir / f"{packet_id}.json"
        path.write_text(json.dumps({
            "schemaVersion": 1,
            "packetID": packet_id,
            "ratingScope": args.scope,
            "instructions": PROFILE_ONLY_PROMPT if args.scope == "profile-only" else WHOLE_RESUME_PROMPT,
            "records": records,
        }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        manifest.append({"packetID": packet_id, "file": path.name})

    args.answer_key.parent.mkdir(parents=True, exist_ok=True)
    args.answer_key.write_text(json.dumps({
        "schemaVersion": 1,
        "ratingScope": args.scope,
        "generationRunSHA256": hashlib.sha256(run_bytes).hexdigest(),
        "ratings": key_rows,
        "packets": manifest,
    }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Prepared {len(manifest)} blinded ATS packets with 30 candidates.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
