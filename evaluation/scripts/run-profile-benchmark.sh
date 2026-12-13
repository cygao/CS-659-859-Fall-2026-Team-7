#!/bin/bash
# Collect the full 10 x 5 on-device profile-tailoring benchmark.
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
export RESUMETUNE_PROFILE_BENCHMARK_DATA_ROOT="$PWD/test_data"
export RESUMETUNE_PROFILE_BENCHMARK_TARGETS="$PWD/evaluation/data/profile-benchmark/targets.json"
export RESUMETUNE_PROFILE_BENCHMARK_OUTPUT="$1"
export RESUMETUNE_PROFILE_BENCHMARK_SERVICE_SHA256="$(shasum -a 256 app/FieldnoteCore/AppleResumeSuggestionService.swift | cut -d ' ' -f 1)"
export RESUMETUNE_PROFILE_BENCHMARK_GUARD_SHA256="$(shasum -a 256 app/FieldnoteCore/ClaimGuard.swift | cut -d ' ' -f 1)"
export RESUMETUNE_PROFILE_BENCHMARK_TEST_SHA256="$(shasum -a 256 tests/FieldnoteCoreTests/ResumeProfileBenchmarkEvaluationTests.swift | cut -d ' ' -f 1)"
export RESUMETUNE_PROFILE_BENCHMARK_SCRIPT_SHA256="$(shasum -a 256 evaluation/scripts/run-profile-benchmark.sh | cut -d ' ' -f 1)"
export RESUMETUNE_PROFILE_BENCHMARK_REVISION="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain --untracked-files=all 2>/dev/null)" ]]; then
    export RESUMETUNE_PROFILE_BENCHMARK_SOURCE_STATE=dirty
else
    export RESUMETUNE_PROFILE_BENCHMARK_SOURCE_STATE=clean
fi

swift test --disable-sandbox --cache-path "${TMPDIR%/}/resumetune-swiftpm-cache" \
    --filter ResumeProfileBenchmarkEvaluationTests/testCollectFiftyProfileBenchmarkPairs
if [[ ! -s "$1" ]]; then
    echo "No run file was written. Check that Apple Intelligence is available on this Mac." >&2
    exit 1
fi
