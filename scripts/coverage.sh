#!/bin/bash
# The /testflight coverage gate: run the logic tests (Tests/) with code coverage and enforce
# scripts/coverage-thresholds.json on xFractal's logic files.
#
# The Mac run cannot measure: xFractalTests is hosted by the sandboxed Mac app, which writes no profile data
# (tried 2026-12-02 and 2026-12-07, Xcode 27.2). So the same tests also build as xFractalLogicTests, hosted by
# the iOS app, and this script runs them on a simulator leased from the machine-wide pool (scheme
# xFractalLogicTests, which only this script uses: Xcode Cloud never runs it). Its own DerivedData, under buildlock.
#   scripts/coverage.sh [--measure]     --measure prints today's numbers per file, without checking
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DD="$REPO/.build/DerivedData-coverage"
OUT="$REPO/.build/coverage"
BUNDLE="$OUT/logic.xcresult"
MEASURE=0
[[ "${1:-}" == "--measure" ]] && MEASURE=1
for tool in coverage-gate simpool buildlock; do
    command -v "$tool" >/dev/null || { echo "error: $tool is not on PATH" >&2; exit 2; }
done

XCB=(-project "$REPO/xFractal.xcodeproj" -scheme xFractalLogicTests -configuration Debug -derivedDataPath "$DD"
     -enableCodeCoverage YES)
mkdir -p "$OUT"
buildlock --folder "$DD" -- xcodebuild build-for-testing "${XCB[@]}" -destination 'generic/platform=iOS Simulator' \
    -quiet > "$OUT/build.log" 2>&1 || { tail -30 "$OUT/build.log" >&2; echo "error: build failed ($OUT/build.log)" >&2; exit 2; }

udid="$(simpool acquire --spec iphone --pid $$)"
trap 'simpool release "$udid" >/dev/null 2>&1 || true' EXIT
rm -rf "$BUNDLE"   # never read a stale result from an earlier run
buildlock --folder "$DD" --no-slot -- xcodebuild test-without-building "${XCB[@]}" -destination "id=$udid" \
    -parallel-testing-enabled NO -collect-test-diagnostics never -resultBundlePath "$BUNDLE" > "$OUT/test.log" 2>&1 \
    || { tail -30 "$OUT/test.log" >&2; echo "error: logic tests failed ($OUT/test.log)" >&2; exit 2; }
grep -E 'Executed [0-9]+ tests' "$OUT/test.log" | tail -1

if [[ $MEASURE == 1 ]]; then
    coverage-gate measure --export "$BUNDLE" --root "$REPO" --sources xFractal
    exit 0
fi
coverage-gate check --export "$BUNDLE" --config "$REPO/scripts/coverage-thresholds.json" --root "$REPO"
