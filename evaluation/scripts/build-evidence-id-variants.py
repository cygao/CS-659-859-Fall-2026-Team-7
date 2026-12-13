#!/usr/bin/env python3
"""Build source-preserving highlight variants and a lexical coverage diagnostic."""
from __future__ import annotations
import argparse, csv, hashlib, json, re
from pathlib import Path
from typing import Any

STOP = set("""a about after all also an and any are as at be been before being between both but by can could did do does doing each for from had has have having he her hers him his how i if in into is it its itself may me might more most must my no nor not of on once only or other our out over own same she should so some such than that the their theirs them themselves then there these they this those through to too under until up very was we were what when where which while who whom why will with would you your yours we them you job role criteria experience requirements required preferred candidate resume source""".split())
TOKEN = re.compile(r"[\w+#.]+", re.UNICODE)


def load(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def write(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def tokens(text: str) -> list[str]:
    return [t.lower().strip("._") for t in TOKEN.findall(text) if len(t.strip("._")) >= 3 and t.lower().strip("._") not in STOP]


def insertion(profile: str, job_title: str, evidence: list[dict[str, str]]) -> str:
    if not evidence:
        return ""
    lines = [f"\n\nSELECTED EVIDENCE FOR {job_title.upper()}"]
    for item in evidence:
        lines.extend((item["sourceContext"], item["sourceQuote"]))
    return "\n" + "\n".join(lines)


def insert_once(source: str, anchor: str, text: str) -> str:
    if source.count(anchor) != 1:
        raise ValueError("The source profile must occur exactly once.")
    point = source.index(anchor) + len(anchor)
    return source[:point] + text + source[point:]


def deterministic_control(record: dict[str, Any], selected: list[str]) -> list[dict[str, str]]:
    by_id = {c["id"]: c for c in record["candidates"]}
    selected_items = [by_id[cid] for cid in selected]
    available = [c for c in record["candidates"] if c["id"] not in set(selected)]
    if not selected_items or len(available) < len(selected_items):
        return []
    def length(item: dict[str, str]) -> int:
        return len(item["sourceContext"]) + len(item["sourceQuote"])
    seed = f"{record['resumeID']}:{record['jobID']}:control"
    jitter = lambda item: hashlib.sha256(f"{seed}:{item['id']}".encode()).hexdigest()
    remaining = list(available)
    chosen = []
    for source in selected_items:
        remaining.sort(key=lambda item: (abs(length(item) - length(source)), jitter(item)))
        chosen.append(remaining.pop(0))
    return chosen


def score(text: str, job: str) -> dict[str, Any]:
    job_terms = sorted(set(tokens(job)))
    text_terms = set(tokens(text))
    matched = [term for term in job_terms if term in text_terms]
    return {"jobTermCount": len(job_terms), "matchedJobTerms": matched,
            "matchedTermCount": len(matched),
            "termCoverage": round(len(matched) / len(job_terms), 4) if job_terms else 0.0}


def build(run_path: Path, output_json: Path, output_csv: Path) -> None:
    if output_json.exists() or output_csv.exists():
        raise ValueError("Choose new output paths.")
    run = load(run_path)
    records = run.get("records")
    if not isinstance(records, list) or len(records) not in (10, 50):
        raise ValueError("Expected a ten-pair pilot or the full 50-pair run.")
    variants = []
    csv_rows = []
    for record in records:
        if record.get("error"):
            variants.append({"resumeID": record["resumeID"], "jobID": record["jobID"], "error": record["error"]})
            continue
        selected_ids = record.get("selectedIDs") or []
        candidate_by_id = {c["id"]: c for c in record["candidates"]}
        if not selected_ids or not record.get("selectionValid") or record.get("sourceEvidenceValidated") is not True:
            variants.append({"resumeID": record["resumeID"], "jobID": record["jobID"],
                             "error": "No valid source-checked selection."})
            continue
        selected = [candidate_by_id[cid] for cid in selected_ids]
        source = record["originalResume"]
        profile = record["originalText"]
        job_title = record["title"]
        targeted_insert = insertion(profile, job_title, selected)
        targeted_resume = insert_once(source, profile, targeted_insert)
        if targeted_resume.replace(targeted_insert, "", 1) != source:
            raise ValueError(f"Targeted variant changed source text outside its insertion: {record['resumeID']}/{record['jobID']}")
        control = deterministic_control(record, selected_ids)
        if not control:
            raise ValueError(f"No matched-length control evidence for {record['resumeID']}/{record['jobID']}.")
        control_insert = insertion(profile, job_title, control)
        control_resume = insert_once(source, profile, control_insert)
        if control_resume.replace(control_insert, "", 1) != source:
            raise ValueError(f"Control variant changed source text outside its insertion: {record['resumeID']}/{record['jobID']}")
        selected_text = "\n".join(item["sourceContext"] + "\n" + item["sourceQuote"] for item in selected)
        control_text = "\n".join(item["sourceContext"] + "\n" + item["sourceQuote"] for item in control)
        selected_score = score(selected_text, record["jobContext"])
        control_score = score(control_text, record["jobContext"])
        variants.append({
            "resumeID": record["resumeID"], "jobID": record["jobID"], "title": job_title,
            "jobContext": record["jobContext"],
            "sourceEvidenceValidated": True, "selectedIDs": selected_ids,
            "controlIDs": [item["id"] for item in control],
            "selectedEvidence": selected, "controlEvidence": control,
            "originalResume": source, "selectedVariantResume": targeted_resume,
            "controlVariantResume": control_resume,
            "duplicateOriginalResume": source,
            "selectedKeywordDiagnostic": selected_score,
            "controlKeywordDiagnostic": control_score,
            "selectedMinusControlMatchedTerms": selected_score["matchedTermCount"] - control_score["matchedTermCount"],
        })
        csv_rows.append({
            "resumeID": record["resumeID"], "jobID": record["jobID"],
            "selectedIDs": ";".join(selected_ids), "controlIDs": ";".join(item["id"] for item in control),
            "selectedMatchedTerms": selected_score["matchedTermCount"],
            "controlMatchedTerms": control_score["matchedTermCount"],
            "selectedTermCoverage": selected_score["termCoverage"],
            "controlTermCoverage": control_score["termCoverage"],
            "selectedMinusControlMatchedTerms": selected_score["matchedTermCount"] - control_score["matchedTermCount"],
        })
    payload = {
        "schemaVersion": 1,
        "generationRun": str(run_path),
        "generationRunSHA256": hashlib.sha256(run_path.read_bytes()).hexdigest(),
        "variantMethod": "Insert up to two source-checked evidence entries after the unchanged profile. Keep the full original resume. Compare with length-matched non-selected source entries.",
        "keywordDiagnostic": "Transparent exact-token overlap with the supplied job context. This is not a semantic relevance score, ATS score, or hiring result.",
        "records": variants,
    }
    write(output_json, payload)
    output_csv.parent.mkdir(parents=True, exist_ok=True)
    with output_csv.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(csv_rows[0]))
        writer.writeheader()
        writer.writerows(csv_rows)
    print(f"Built {len(csv_rows)} targeted and control variants; {len(records)-len(csv_rows)} generation errors or invalid selections.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("generation_run", type=Path)
    parser.add_argument("variant_output", type=Path)
    parser.add_argument("diagnostic_csv", type=Path)
    args = parser.parse_args()
    try:
        build(args.generation_run, args.variant_output, args.diagnostic_csv)
    except (ValueError, KeyError, TypeError) as exc:
        print(f"error: {exc}")
        return 2
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
