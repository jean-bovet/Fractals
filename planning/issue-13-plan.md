# Issue #13: the coverage gate in the `/testflight` test gate

Status: plan revision 2 (2026-12-08), not implemented.

GitHub issue jean-bovet/xFractal#13. Give xFractal the coverage gate every other app has: `scripts/coverage.sh`
hands a test run's coverage to `coverage-gate check` with `scripts/coverage-thresholds.json`, as part of the
`/testflight` full run.

## Revision history

- **Revision 2** (2026-12-08), Codex plan review round 1 (no blocker, 3 should-fix, all accepted): the stale check
  also covers `Tests/` and `GalleryTests/`; the simulator lease, the test run and the release sit in one subshell,
  so the lease is given back before the gallery starts; `scripts/test_coverage.sh` tests the wrapper with a stub
  `coverage-gate` and is in the landing command (the earlier "no script test" decision is withdrawn).
  Round 2 (Codex, on the revision's diff): nothing found, `substantive: no`. Two rounds, plan ready to implement.
- **Revision 1** (2026-12-08): first plan, after two throw-away spikes in the scratchpad (Facts).

## Problem, with evidence

- `/testflight` §5 has no coverage gate (`.claude/skills/testflight/SKILL.md:169-175`): `xFractalTests` is hosted by
  the sandboxed Mac app (`xFractal.xcodeproj/project.xcproj:67-92`, `xFractal-MAS.entitlements`), and a Mac run with
  `-enableCodeCoverage YES` passes but writes no profile data (tried 2026-12-02, Xcode 27.2).
- `.claude/skills/develop/gates.md:184-185` says the same from the other side: "Full run: … No coverage command."
- `scripts/` has no `coverage.sh` and no `coverage-thresholds.json`, on this branch or on `main`.
- The logic tests exist only as a macOS target: the `Tests` folder belongs to `xFractalTests` alone
  (`project.xcproj:31`), and the `xFractal-iOS` scheme tests only `xFractalGalleryTests`
  (`xFractal-iOS.xcscheme`, `Testables`).

## Facts (spikes of 2026-12-08, Xcode 27.2, iPhone 17 Pro simulator from the pool, nothing kept)

1. **The iOS Simulator run writes coverage.** The unchanged `xFractal-iOS` scheme, built with `build-for-testing`
   and run with `test-without-building`, both with `-enableCodeCoverage YES` and a `-resultBundlePath`: 36 tests (3
   skipped), and `xcrun xccov view --report --json` on the bundle lists every file of `xFractal/`. The issue's
   first option works; the second (a test target with no host) is not needed.
2. **The logic tests run on iOS.** In a copy of the tree: a second iOS test target, copied from
   `xFractalGalleryTests`, with the `Tests` folder as its sources and the two AppKit files
   (`MacWindowSnapshotTests.swift`, `ContentViewInitTests.swift`) wrapped in `#if os(macOS)`; one more
   `TestableReference` in the `xFractal-iOS` scheme. It built with no warning of ours and ran 79 tests, 0 failures,
   in under a second (82 on the Mac, minus 1 Mac window capture and 2 `ContentViewInitTests`). The tests that read
   the source tree through `#filePath` (`LocalizationTests`) pass on the simulator.
3. **The numbers are stable.** The whole scheme (gallery tests + logic tests), run twice, gave the same lines both
   times: `FractalMath.swift` 111/111 (100.00%), `FractalState.swift` 283/291 (97.25%), `FractalRenderer.swift`
   89/132 (67.42%). The logic tests alone (`-only-testing`) give 100%, 89.69% (261/291) and the same 67.42%.
4. **`coverage-gate` takes the bundle as it is.** `coverage-gate check --export <the .xcresult>` with a thresholds
   file of the shape below printed the three group lines and exited 0; with one minimum raised by a point it printed
   `FAIL …` and exited 1.
5. `coverage-gate` only accepts folders as `sources` and requires every `.swift` file under them to be in one group
   or excluded with a reason (`coverage-gate` `source_files`, `evaluate`). `xFractal/` is one flat folder of six
   Swift files.
6. Xcode Cloud's `TestFlight` workflow runs no `xcodebuild test` (build 230: two archive actions and two TestFlight
   distribution actions), and a test target is not built by an archive: the scheme change does not reach the cloud.
7. `scripts/snapshot-gallery.sh:462` runs `-only-testing:xFractalGalleryTests` with `-enableCodeCoverage NO`: a new
   test target in the scheme is built by its `build-for-testing` but never run by it.

## Design

The smallest change that gives a real number: run the existing logic tests a second time on the iOS Simulator, where
coverage works, and read that run's result bundle.

### 1. An iOS logic test target

- `xFractal.xcodeproj/project.xcproj`: a new target `xFractalLogicTests`, a copy of `xFractalGalleryTests`
  (`project.xcproj:119-144`: unit-test bundle, hosted by `xFractal-iOS`, `SDKROOT iphoneos`) with its own id, product
  `Products/xFractalLogicTests.xctest` (one more line in the Products group) and bundle id
  `com.arizonasoftware.xFractalLogicTests`. The `Tests` folder's `target-membership` becomes
  `[ "xFractalTests", "xFractalLogicTests" ]`: the folder stays synchronized, so a new test file joins both targets
  with no project edit.
- `xFractal.xcodeproj/xcshareddata/xcschemes/xFractal-iOS.xcscheme`: a second `TestableReference` for the new target
  (`parallelizable = "NO"`, like the first). The scheme's name does not change.
- `Tests/MacWindowSnapshotTests.swift` and `Tests/ContentViewInitTests.swift`: the whole file inside
  `#if os(macOS)` … `#endif` (they import AppKit). No other test file changes; no production code changes.
- The Mac target `xFractalTests` is untouched and still runs its 82 tests: the Mac gate of `/develop` stays what it is.

### 2. `scripts/coverage.sh` and `scripts/coverage-thresholds.json`

- `scripts/coverage.sh`: the 27-line script of the other apps (the reference with one app target and no package is
  BChess's `scripts/coverage.sh`), with `SOURCES=(xFractal)` and `.swift` only. It runs no test: it reads
  `.build/coverage/tests.xcresult` (or the bundle given as argument), exits 2 when `coverage-gate` is not on `PATH`,
  when the bundle is missing, or when a Swift file of `xFractal/`, `Tests/` or `GalleryTests/` is newer than the
  bundle (the measured sources and the tests that produce the number; one more loop than the other apps' script,
  whose tests live outside the app's folders too), and otherwise ends with
  `coverage-gate check --export … --config scripts/coverage-thresholds.json --root <repo>`. `--measure` prints
  today's numbers without checking. Executable bit set.
- `scripts/test_coverage.sh`: a short shell test in the manner of `scripts/test_snapshot_gallery.sh` (a temporary
  tree holding a copy of the script and one Swift file per folder, a stub `coverage-gate` first on `PATH` that
  records its arguments and exits with a chosen status). Cases: no `coverage-gate` on `PATH` → 2; no bundle → 2; a
  file of `xFractal/`, then of `Tests/`, then of `GalleryTests/` newer than the bundle → 2 naming it, and the stub
  not called; a fresh bundle → the stub gets `check --export <bundle> --config …/coverage-thresholds.json --root
  <tree>` and its exit status (0, then 1) is the script's; a bundle given as argument is the one passed on;
  `--measure` calls `measure --sources xFractal` and exits 0. Ends with `OK` and exit 0, or names the failed case.
- `scripts/coverage-thresholds.json`:

  ```json
  {
    "sources": ["xFractal"],
    "groups": {
      "FractalMath": { "paths": ["xFractal/FractalMath.swift"], "min": 100 },
      "FractalState": { "paths": ["xFractal/FractalState.swift"], "min": 97 },
      "FractalRenderer": { "paths": ["xFractal/FractalRenderer.swift"], "min": 67 }
    },
    "exclude": [
      { "path": "xFractal/ContentView.swift", "reason": "SwiftUI views: no logic to unit-test, every screen state is a preview-gallery scenario" },
      { "path": "xFractal/FractalView.swift", "reason": "The MTKView wrapper and its gesture wiring: glue, verified by hand and by the gallery" },
      { "path": "xFractal/xFractalApp.swift", "reason": "The app's entry point: no logic" }
    ]
  }
  ```

  The three minimums are the numbers of Fact 3 rounded down; the implementer measures again on the real tree
  (two runs) and writes what it measures, rounded down, taking the lower run if they ever differ. A new Swift file
  in `xFractal/` makes the gate exit 2 until it is put in a group or excluded: that is the tool's rule and wanted.

### 3. The run that feeds it, in `/testflight` §5

After the Mac test run and before the gallery, the same build folder:

```bash
caffeinate -is buildlock --folder "$dd" -- \
  xcodebuild build-for-testing -project xFractal.xcodeproj -scheme xFractal-iOS -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$dd" -enableCodeCoverage YES
rm -rf .build/coverage && mkdir -p .build/coverage   # xcodebuild refuses an existing result bundle
(   # a subshell: its exit gives the simulator back before the gallery asks the pool for one
  udid=$(simpool acquire --spec iphone --pid $$) || exit 1
  trap 'simpool release "$udid" --app ch.arizonasoftware.xfractal' EXIT
  caffeinate -is buildlock --folder "$dd" --no-slot -- \
    xcodebuild test-without-building -project xFractal.xcodeproj -scheme xFractal-iOS -configuration Debug \
    -destination "id=$udid" -parallel-testing-enabled NO -collect-test-diagnostics never -derivedDataPath "$dd" \
    -enableCodeCoverage YES -resultBundlePath "$PWD/.build/coverage/tests.xcresult"
)
scripts/coverage.sh > <scratch>/coverage.log 2>&1; echo "exit $?"
```

Green: `** TEST EXECUTE SUCCEEDED **`, the two `Executed` totals (36 tests with 3 skipped for the gallery bundle, 79
for the logic bundle, more with each new test), then `scripts/coverage.sh` exit 0 with its three lines. The whole
scheme is run, not the logic bundle alone: the gallery's plain tests exercise `FractalState.swift` through the real
views (97% against 89%), and it is the scheme's own test action with no selection to maintain.

### 4. Docs and skills

- `.claude/skills/testflight/SKILL.md`: §5 gets the commands above after the Mac run; the "None yet" paragraph
  (`:169-175`) becomes the standard coverage-gate text of the other apps (CaVa's `/testflight` §5 is the model:
  what the script does, never lower a minimum or add an exclusion without Jean, name a group a whole percent above
  its minimum) ending with this repo's facts: the bundle it reads, the three groups and their minimums with the
  date, the three excluded files, and why the Mac run cannot feed it. §10 (`:266`) adds "the coverage gate's line
  per group (measured, minimum), naming any group a whole percent above its minimum".
- `.claude/skills/develop/gates.md`: "Script tests" (`:196-198`) adds `scripts/test_coverage.sh`; the warnings gate's iOS line builds both iOS test targets
  (`-target xFractalGalleryTests -target xFractalLogicTests`), so a test that only compiles on the Mac is caught at
  the step, not at the next TestFlight build; "Full run" (`:184-185`) names the iOS run and `scripts/coverage.sh`
  instead of "No coverage command".
- `AGENTS.md`: Layout says `Tests/` builds into two targets (`xFractalTests` on the Mac, `xFractalLogicTests` on
  iOS, a Mac-only test file wraps itself in `#if os(macOS)`); "Build and test" gets a short "Coverage" entry
  (`scripts/coverage.sh`, `--measure`, where the bundle comes from, `scripts/test_coverage.sh`).
- `README.md:29-32` stays: the Mac command is still how a contributor runs the logic tests.

## Alternatives rejected

- **A test target with no host, on macOS** (the issue's second option): the tests use `@testable import xFractal`,
  so the logic files would have to be compiled into a second module or moved to a package. More project and a
  second way to build the same files, for a result option 1 already gives.
- **Adding `Tests/` to `xFractalGalleryTests`** (one line instead of a target): the gallery script runs that whole
  bundle once per language (`snapshot-gallery.sh:462`, with `-testLanguage`), so 79 logic tests would ride along in
  every gallery run and in ten languages.
- **Coverage from the gallery run itself** (`-enableCodeCoverage YES` in `snapshot-gallery.sh`): it has its own
  persistent build folder and a lifecycle test suite; a separate 40-second run is simpler than a new mode there.
- **Turning the sandbox off for the Debug Mac app** so the Mac run can write its profile: the tests would then run
  in an app that is not the one that ships (other container, other `UserDefaults` path).
- **Moving the three logic files into a subfolder** so `sources` needs no exclusion: churn in `AGENTS.md`, the
  skills and every plan that names the paths, to save three lines of JSON.
- **Membership exceptions in the project** instead of `#if os(macOS)` for the two Mac-only test files: the rule
  would sit in the project file, away from the file it concerns; `#if os(macOS)` is the repo's convention.

## Test plan

No production logic changes, so there is no red-then-green unit test; what is proven is the gate itself.

- Step 1: the Mac test gate (`gates.md` § This repo's gates) still ends `** TEST EXECUTE SUCCEEDED **` with 82
  tests, 1 skipped (the `#if` wrappers change nothing on the Mac). The iOS run of Design §3 ends
  `** TEST EXECUTE SUCCEEDED **` with 36 (3 skipped) and 79. The warnings gate, both platforms, the iOS line with
  both test targets: no `warning:` or `error:` of ours.
- Step 2, the gate works both ways (the issue's "done when"), on the bundle of the step-1 run:
  - `scripts/coverage.sh` prints the three group lines and exits 0;
  - with one minimum raised above the measured number in the working tree, it prints `FAIL` and exits 1; then
    `git checkout -- scripts/coverage-thresholds.json` and `git status` clean (never committed);
  - `scripts/coverage.sh --measure` prints `xFractal` and the total;
  - `scripts/test_coverage.sh` (written first, red while `coverage.sh` does not exist, then green) proves the
    wrapper's own paths with a stub gate: the three exit-2 cases (no tool, no bundle, a newer file in each of the
    three folders), the arguments passed on, the gate's 0 and 1 propagated, `--measure`;
  - the other script tests, because `scripts/` changed: `python3 -m unittest discover -s scripts -p
    'test_preview_gallery.py'` and `scripts/test_snapshot_gallery.sh`.
- Step 3 (docs only): `git diff --check`; `skills-lint --repo xFractal --checkout "$PWD"` prints `clean`; every
  command in §5 is the one that was run in steps 1 and 2, character for character.
- Not run here: the gallery (no screen changes) and `scripts/snapshot-gallery.sh` itself (Fact 7; its
  `build-for-testing` builds one more small target).
- Landing command, on a fresh `<dd>`: the Mac test gate (`xFractalTests`, all 82: the two wrapped files are part of
  it), then the iOS run of Design §3 (`xFractalGalleryTests` and `xFractalLogicTests` on one leased iPhone 17 Pro)
  followed by `scripts/coverage.sh`, then the warnings gate for `xFractalTests`, `xFractalGalleryTests` and
  `xFractalLogicTests`, then `scripts/test_coverage.sh` and the two gallery script tests.

## Invariants

- Pure logic in `FractalMath.swift` / `FractalState.swift`, tested: holds, and is now measured.
- Math stays platform-agnostic: holds, and gets stronger: the logic tests now also run on iOS.
- Product name, bundle id `ch.arizonasoftware.xfractal`, scheme names: hold. The scheme `xFractal-iOS` gains a
  testable, nothing is renamed; the new test target has its own bundle id, like the two existing ones.
- No `#Preview`: not applicable.
- The project is the checked-in JSON `project.xcproj`, edited by hand: holds (Fact 2 did exactly this edit).
- `docs/appcast.xml` frozen: not touched.

## Risks and rollout

- **Both platforms.** The Mac app and its tests are unchanged. The iOS app is unchanged; its scheme tests one more
  bundle.
- **Xcode Cloud.** Not reached (Fact 6): archives do not build test targets and the workflow has no test action.
  If one is ever added for `xFractal-iOS`, the `#filePath` tests need the checkout on the test machine.
- **Numeric precision, the Metal shader, saved state.** No production code changes. One benefit: the double-float
  and perturbation tests now also run on the simulator's arm64 slice.
- **`FractalRenderer.swift` at 67%.** No test calls the renderer; its lines run because the hosted app draws while
  the tests run. Three runs gave the same 89/132, including one that lasted under a second, so the drawn path is
  reached at launch. If the number ever drops with no code change, that is the first place to look.
- **The stale check** compares modification times: a checkout that touches a Swift file of `xFractal/`, `Tests/` or
  `GalleryTests/` after the run makes the script exit 2 and ask for a new run, never a false green.
- **Public repo.** The scripts and the plan carry no absolute home path, team id or email.
- **One build folder for both platforms** (`.build/DerivedData`): the products go to `Debug/` and
  `Debug-iphonesimulator/`. The spikes used a folder of their own; step 1 confirms the shared one.

## Decisions taken

- The issue's first option (iOS Simulator), because the spike shows it works.
- A new target named `xFractalLogicTests`, bundle id `com.arizonasoftware.xFractalLogicTests`, after the pattern of
  `xFractalGalleryTests`.
- The coverage run is the whole `xFractal-iOS` test action, not the logic bundle alone (Design §3).
- `sources` is `xFractal` with the three view and glue files excluded, each with its reason; the issue names the
  three groups, so the exclusions are the gate's first setting, not a later loosening.
- Starting minimums: what the implementer measures, rounded down (today 100, 97, 67).
- The Mac run stays the `/develop` test gate; the iOS run and the coverage gate are full-run only (`/testflight`),
  as in the other apps. `/develop` only gains the iOS logic target in its warnings build.
- `coverage.sh` gets a script test with a stub gate (review round 1); the real `coverage-gate` keeps its own tests
  in maestro and is exercised here by the landing command's `scripts/coverage.sh`.
- `/release` is not changed: it publishes the build `/testflight` already gated.

## Decision left open for Jean

None.

## Steps

1. **iOS logic test target** — `project.xcproj` (target, product, `Tests` membership), the `xFractal-iOS` scheme's second testable, `#if os(macOS)` around the two AppKit test files; Mac gate, iOS run and warnings gate green.
2. **The gate** — `scripts/test_coverage.sh` first (red), then `scripts/coverage.sh` and `scripts/coverage-thresholds.json` with the measured minimums; exits 0 and 1 shown on the real bundle as the test plan says.
3. **Docs and skills** — `/testflight` §5 and §10, `gates.md`, `AGENTS.md`; `skills-lint` clean. The landing commit says `Closes #13`.
