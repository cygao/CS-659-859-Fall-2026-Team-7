#!/bin/bash
# Collect the 50 synthetic resume/job outputs from the app's local model service.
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
export RESUMETUNE_ATS_DATA_ROOT="$PWD/test_data"
export RESUMETUNE_ATS_OUTPUT="$1"
export RESUMETUNE_ATS_RESUME_SHA256="$(shasum -a 256 "$RESUMETUNE_ATS_DATA_ROOT/resumes.json" | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_JOB_SHA256="$(shasum -a 256 "$RESUMETUNE_ATS_DATA_ROOT/jobs.json" | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_SERVICE_SHA256="$(shasum -a 256 app/FieldnoteCore/AppleResumeSuggestionService.swift | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_GUARD_SHA256="$(shasum -a 256 app/FieldnoteCore/ClaimGuard.swift | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_TEST_SHA256="$(shasum -a 256 tests/FieldnoteCoreTests/ATSBenchmarkEvaluationTests.swift | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_SCRIPT_SHA256="$(shasum -a 256 evaluation/scripts/run-ats-benchmark.sh | cut -d ' ' -f 1)"
export RESUMETUNE_ATS_REVISION="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain --untracked-files=all 2>/dev/null)" ]]; then
    export RESUMETUNE_ATS_SOURCE_STATE=dirty
else
    export RESUMETUNE_ATS_SOURCE_STATE=clean
fi

swift test --disable-sandbox --cache-path "${TMPDIR%/}/resumetune-swiftpm-cache" \
    --filter ATSBenchmarkEvaluationTests
if [[ ! -s "$1" ]]; then
    echo "No run file was written. Check that Apple Intelligence is available on this Mac." >&2
    exit 1
fi
