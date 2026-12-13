#!/bin/bash
# Collect a small synthetic prompt-and-temperature pilot on this Mac.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || "$1" != /* || -e "$1" ]]; then
    echo "Usage: $0 /absolute/path/to/new-pilot-run.json [manifest.json]" >&2
    exit 2
fi
if [[ ! -d "$(dirname "$1")" ]]; then
    echo "The output directory must exist." >&2
    exit 2
fi

cd "$(dirname "$0")/../.."
export RESUMETUNE_PILOT_DATA_ROOT="$PWD/test_data"
export RESUMETUNE_PILOT_MANIFEST="${2:-$PWD/evaluation/data/prompt-pilot-2026-12/profile-pairs.json}"
if [[ ! -f "$RESUMETUNE_PILOT_MANIFEST" ]]; then
    echo "The pilot manifest does not exist: $RESUMETUNE_PILOT_MANIFEST" >&2
    exit 2
fi
export RESUMETUNE_PILOT_OUTPUT="$1"
export RESUMETUNE_PILOT_SERVICE_SHA256="$(shasum -a 256 app/FieldnoteCore/AppleResumeSuggestionService.swift | cut -d ' ' -f 1)"
export RESUMETUNE_PILOT_REVISION="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain --untracked-files=all 2>/dev/null)" ]]; then
    export RESUMETUNE_PILOT_SOURCE_STATE=dirty
else
    export RESUMETUNE_PILOT_SOURCE_STATE=clean
fi

swift test --disable-sandbox --cache-path "${TMPDIR%/}/resumetune-swiftpm-cache" \
    --filter ResumePromptPilotEvaluationTests/testCollectPromptPilot
if [[ ! -s "$1" ]]; then
    echo "No pilot file was written. Check that Apple Intelligence is available on this Mac." >&2
    exit 1
fi
