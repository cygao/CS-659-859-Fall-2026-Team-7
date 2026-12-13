#!/bin/bash
# Collect Apple on-device evidence-ID selections for all 50 synthetic pairs.
set -euo pipefail

if [[ $# -ne 1 || "$1" != /* || -e "$1" ]]; then
    echo "Usage: $0 /absolute/path/to/new-run.json" >&2
    exit 2
fi
if [[ ! -d "$(dirname "$1")" ]]; then
    echo "The output directory must exist." >&2
    exit 2
fi

cd "$(dirname "$0")/../.."
export RESUMETUNE_EVIDENCE_ID_PILOT_DATA_ROOT="$PWD/test_data"
export RESUMETUNE_EVIDENCE_ID_PILOT_PAIRS="$PWD/evaluation/data/evidence-id-benchmark-2026-12/pairs.json"
export RESUMETUNE_EVIDENCE_ID_PILOT_EXPECTED_PAIRS=50
export RESUMETUNE_EVIDENCE_ID_PILOT_OUTPUT="$1"
export RESUMETUNE_EVIDENCE_ID_PILOT_SERVICE_SHA256="$(shasum -a 256 app/FieldnoteCore/AppleResumeSuggestionService.swift | cut -d ' ' -f 1)"
export RESUMETUNE_EVIDENCE_ID_PILOT_GUARD_SHA256="$(shasum -a 256 app/FieldnoteCore/ClaimGuard.swift | cut -d ' ' -f 1)"
export RESUMETUNE_EVIDENCE_ID_PILOT_TEST_SHA256="$(shasum -a 256 tests/FieldnoteCoreTests/ResumeEvidenceIDSelectionPilotEvaluationTests.swift | cut -d ' ' -f 1)"
export RESUMETUNE_EVIDENCE_ID_PILOT_SCRIPT_SHA256="$(shasum -a 256 evaluation/scripts/run-evidence-id-benchmark.sh | cut -d ' ' -f 1)"
export RESUMETUNE_EVIDENCE_ID_PILOT_REVISION="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain --untracked-files=all 2>/dev/null)" ]]; then
    export RESUMETUNE_EVIDENCE_ID_PILOT_SOURCE_STATE=dirty
else
    export RESUMETUNE_EVIDENCE_ID_PILOT_SOURCE_STATE=clean
fi

swift test --disable-sandbox --cache-path "${TMPDIR%/}/resumetune-swiftpm-cache" \
    --filter ResumeEvidenceIDSelectionPilotEvaluationTests/testCollectEvidenceIDPairs
if [[ ! -s "$1" ]]; then
    echo "No run file was written. Check that Apple Intelligence is available on this Mac." >&2
    exit 1
fi
