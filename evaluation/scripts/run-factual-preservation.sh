#!/bin/bash
# Collect synthetic cases for manual factual review. Requires a new output file.
set -euo pipefail
if [[ $# -ne 2 || ( "$1" != "development" && "$1" != "verification" ) ]]; then
    echo "Usage: $0 development|verification /absolute/path/to/new-output.json" >&2
    exit 2
fi
if [[ "$2" != /* || -e "$2" ]]; then
    echo "Choose an absolute output path that does not exist." >&2
    exit 2
fi
if [[ ! -d "$(dirname "$2")" ]]; then
    echo "The output directory must exist." >&2
    exit 2
fi
cd "$(dirname "$0")/../.."
input="$PWD/evaluation/data/factual-preservation/$1.json"
export RESUMETUNE_EVAL_INPUT="$input"
export RESUMETUNE_EVAL_OUTPUT="$2"
export RESUMETUNE_EVAL_SHA256="$(shasum -a 256 "$input" | cut -d ' ' -f 1)"
export RESUMETUNE_EVAL_REVISION="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain --untracked-files=all 2>/dev/null)" ]]; then
    export RESUMETUNE_EVAL_SOURCE_STATE=dirty
else
    export RESUMETUNE_EVAL_SOURCE_STATE=clean
fi
swift test --filter SyntheticModelEvaluationTests
