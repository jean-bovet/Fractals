#!/bin/bash
# Checks for scripts/coverage.sh (planning/issue-13-plan.md): a copy of the script in a temporary tree, a stub
# `coverage-gate` first on PATH that records its arguments and exits with a chosen status.
#
#   scripts/test_coverage.sh        # prints OK and exits 0, or names the failed case
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${COVERAGE_SCRIPT:-$ROOT/scripts/coverage.sh}"
FAILED=0
SYSPATH="/usr/bin:/bin"

fail() { echo "FAIL $1" >&2; FAILED=1; }

setup() {   # a tree with one Swift file per measured folder, a fresh bundle, and a stub gate
    T="$(cd "$(mktemp -d)" && pwd -P)"
    mkdir -p "$T/scripts" "$T/xFractal" "$T/Tests" "$T/GalleryTests" "$T/bin" "$T/.build/coverage/tests.xcresult"
    cp "$SCRIPT" "$T/scripts/coverage.sh" 2>/dev/null
    echo '{}' > "$T/scripts/coverage-thresholds.json"
    for f in xFractal Tests GalleryTests; do echo "// $f" > "$T/$f/A.swift"; done
    touch -t 202001010000 "$T/xFractal/A.swift" "$T/Tests/A.swift" "$T/GalleryTests/A.swift"
    cat > "$T/bin/coverage-gate" <<'STUB'
#!/bin/bash
echo "$*" >> "$STUB_LOG"
exit "${STUB_STATUS:-0}"
STUB
    chmod +x "$T/bin/coverage-gate"
    export STUB_LOG="$T/calls.log" STUB_STATUS=0
    : > "$STUB_LOG"
}
run() { PATH="$T/bin:$SYSPATH" /bin/bash "$T/scripts/coverage.sh" "$@" > "$T/out" 2>&1; echo $?; }
calls() { cat "$STUB_LOG"; }

# 1. no coverage-gate on PATH -> 2
setup; rm "$T/bin/coverage-gate"
[ "$(run)" = 2 ] || fail "no coverage-gate: exit 2"
grep -q "coverage-gate is not on PATH" "$T/out" || fail "no coverage-gate: message"

# 2. no bundle -> 2, gate not called
setup; rm -rf "$T/.build/coverage/tests.xcresult"
[ "$(run)" = 2 ] || fail "no bundle: exit 2"
[ -z "$(calls)" ] || fail "no bundle: gate called"

# 3. a newer file in each folder -> 2, names it, gate not called
for d in xFractal Tests GalleryTests; do
    setup; touch "$T/$d/A.swift"
    [ "$(run)" = 2 ] || fail "newer file in $d: exit 2"
    grep -q "$d/A.swift" "$T/out" || fail "newer file in $d: names it"
    [ -z "$(calls)" ] || fail "newer file in $d: gate called"
done

# 4. fresh bundle -> the gate gets check with the bundle, the config and the root; its status is the script's
setup; touch "$T/.build/coverage/tests.xcresult"
[ "$(run)" = 0 ] || fail "fresh bundle: exit 0"
[ "$(calls)" = "check --export $T/.build/coverage/tests.xcresult --config $T/scripts/coverage-thresholds.json --root $T" ] \
    || fail "fresh bundle: arguments ($(calls))"
STUB_STATUS=1; : > "$STUB_LOG"
[ "$(run)" = 1 ] || fail "gate status 1 is the script's"

# 5. a bundle given as argument is the one passed on
setup; mkdir "$T/other.xcresult"; touch "$T/other.xcresult"
[ "$(run "$T/other.xcresult")" = 0 ] || fail "argument bundle: exit 0"
case "$(calls)" in "check --export $T/other.xcresult "*) ;; *) fail "argument bundle: passed on ($(calls))";; esac

# 6. --measure calls measure --sources xFractal; the gate's status is the script's
setup; touch "$T/.build/coverage/tests.xcresult"; STUB_STATUS=0
[ "$(run --measure)" = 0 ] || fail "--measure: exit 0"
case "$(calls)" in "measure --export $T/.build/coverage/tests.xcresult --root $T --sources xFractal --extension .swift") ;; *) fail "--measure: arguments ($(calls))";; esac

STUB_STATUS=1
[ "$(run --measure)" = 1 ] || fail "--measure: gate status 1 is the script's"

[ "$FAILED" = 0 ] && echo OK
exit "$FAILED"
