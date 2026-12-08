#!/bin/bash
# The /testflight coverage gate: enforce scripts/coverage-thresholds.json on the logic files of xFractal/.
# No test runs here. The full run's iOS test command has code coverage on and writes its result bundle to
# .build/coverage/tests.xcresult (see /testflight §5); this script reads it, or the bundle given as argument.
#   scripts/coverage.sh [--measure] [RUN.xcresult]     --measure prints today's numbers per folder, without checking
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SOURCES=(xFractal)
CHECKED=(xFractal Tests GalleryTests)   # the measured sources and the tests that produce the number
MEASURE=0
if [[ "${1:-}" == "--measure" ]]; then MEASURE=1; shift; fi
BUNDLE="${1:-$REPO/.build/coverage/tests.xcresult}"
command -v coverage-gate >/dev/null || { echo "error: coverage-gate is not on PATH" >&2; exit 2; }
[[ -d "$BUNDLE" ]] || { echo "error: no test result at $BUNDLE: run the full test run of /testflight §5 first" >&2; exit 2; }

# A result older than a source or test file says nothing about the tree that goes out.
for folder in "${CHECKED[@]}"; do
    NEWER="$(find "$REPO/$folder" -type f -name '*.swift' -newer "$BUNDLE" -print -quit)"
    [[ -z "$NEWER" ]] || { echo "error: $NEWER changed after the test run in $BUNDLE: run the tests again" >&2; exit 2; }
done

if [[ $MEASURE == 1 ]]; then
    ARGS=()
    for folder in "${SOURCES[@]}"; do ARGS+=(--sources "$folder"); done
    coverage-gate measure --export "$BUNDLE" --root "$REPO" "${ARGS[@]}" --extension .swift
    exit 0
fi
coverage-gate check --export "$BUNDLE" --config "$REPO/scripts/coverage-thresholds.json" --root "$REPO"
