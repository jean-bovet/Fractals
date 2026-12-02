# Preview gallery scripts: the shared rules (issue #10)

Status: revision 3 (2026-11-30). Implemented on the branch `jean-bovet/fix-github-issue-10` (pull request for issue #10), not landed.

Revisions: r2 after plan review round 1 (`reviewer: codex`): the holder line is cleared when the locked run ends (a
reused pid); the isolation interval is defined and ends after the store's debounce; the boundary line is composed by
one measurement type that a plain test drives through a production `StateStore` save and a real `URLSession.shared`
request; the isolation snapshot is two optional values, not a dictionary. r3 after round 2 (`reviewer: codex`, no
blocker): the network boundary is unregistered on every exit of `testRenderGallery`; a test whose only pending write is
the 0.5 s journal save, so removing the drain wait fails it. Implementation review (`reviewer: codex`, no blocker):
`cancel()` proven by a loopback request; the holder line asserted mid-run; the "only `KILL`" claim corrected; the
`begin` factory replaced by the initializer.

## Problem, with evidence

`.claude/skills/preview-gallery/SKILL.md` (§ Status, lines 64-68) lists three behaviours of the shared preview-gallery
rules that xFractal's scripts do not have. Issue #10 has one box for each.

1. **Done line.** `scripts/preview-gallery.py` `do_check` ends with
   `CHECK OK [en]: <n> cards, … (<k> skipped, not rendered on this pass)` (line 632): the skipped cards are counted,
   not named, and their reasons are only on the page and in `manifest.json`. `do_import` ends with
   `imported <n> image(s) into <dir>/` (line 190) whether the import was partial or not: after an `--only` run nothing
   says how many cards are new and how many are from earlier runs.
2. **Lock timeout.** `scripts/snapshot-gallery.sh` lines 120-147: the wrapper runs the script again under
   `/usr/bin/lockf`; after the wait it prints `another gallery run still holds the lock after 10 minutes` and exits 75.
   It does not say who holds the lock, and "10 minutes" is printed whatever `XFRACTAL_SNAPSHOT_LOCK_WAIT` is.
3. **Boundary line.** `scripts/snapshot-gallery.sh` line 458 prints a fixed `network: none`. `SnapshotGalleryTests`
   prints no boundary line, so nothing is counted and nothing gates the run.

## Design

The smallest change for each box; nothing else in the scripts moves.

### 1. Done line (`scripts/preview-gallery.py`)

- `do_check`, on success: the `CHECK OK` line is unchanged (same count `len(manifest)`, same
  `(<k> skipped, not rendered on this pass)` suffix), then one line for each skipped entry, in manifest order:
  `<slug> skipped: <why>`.
- `do_import` with `--partial`: the last line becomes
  `imported <n> image(s) into <dir>/: <r> card(s) rendered, <k> kept from earlier imports`.
  `r` = entries of the final manifest whose slug has a PNG in this import's source folder. `k` = entries of the final
  manifest that are not rendered by this import, not `skipped`, and have at least one image in the gallery folder.
  A full import keeps today's line (it replaces the folder: nothing is kept).
- The module docstring says both.

### 2. The lock timeout names the holder (`scripts/snapshot-gallery.sh`)

The `lockf` wrapper stays (it is not what the issue asks to change; see Alternatives).

- The wrapper passes the lock's path to the locked run: `XFRACTAL_GALLERY_LOCKED="$LOCK"` (today `1`; only tested for
  non-empty).
- The locked run, as its first act after the `XFRACTAL_GALLERY_LOCKED` block, writes one line into the lock file:
  `pid <its pid> · <checkout root> · since <YYYY-MM-DD HH:MM:SS>` (`> "$XFRACTAL_GALLERY_LOCKED"`: a separate open,
  the truncation does not touch `lockf`'s lock, and `lockf -k` keeps the file).
- The locked run empties the file again when it ends, while `lockf` still holds the lock for it (so it can never erase
  a later holder's line): an `EXIT` trap set with the write covers the exits before the cleanup trap replaces it, and
  `cleanup` empties it as its last act before `exit`. A line therefore outlives its run only when the run was killed
  with `KILL`, or by a second signal during its cleanup (the cleanup resets the signal traps, as before this plan, so a
  second signal ends it at once; an `EXIT` trap set inside the cleanup is not run then, tried during the
  implementation review). Either way the process is gone, so `lock_holder` below never names it.
- `lock_holder` in the wrapper reads the first line; it is the holder only when it starts with `pid <n>` and that
  process is alive (`kill -0`). Otherwise it prints `holder not recorded` (the lock is held by something that wrote no
  line: an older copy of the script in another worktree, or a bare `lockf`; a line left by a killed run has a dead
  pid). Residual, accepted: a run killed that way whose pid the system has since given to another process, while
  yet another run holds the lock without a line, is named wrongly; the message is a hint for a human, never used to
  signal or steal anything.
- Messages (stderr), with the real wait:
  `snapshot-gallery: waiting for another gallery run (up to <wait> s): <holder>` and, with exit 75,
  `snapshot-gallery: another gallery run still holds the lock after <wait> s: <holder>` (the holder read again at
  that moment).

### 3. Boundary line (`GalleryTests/`, `scripts/snapshot-gallery.sh`)

The form is Chorelus's: `gallery: boundaries isolation=<n> network=<n>`.

- New file `GalleryTests/GalleryBoundaries.swift` (the test target takes the whole folder; `project.yml` unchanged, the
  project is regenerated with `xcodegen generate` so the file is in the checked-in project):
  - `GalleryNetworkBoundary: URLProtocol`: while registered, counts and refuses (`URLError(.notConnectedToInternet)`)
    every http(s) request that reaches `URLSession.shared`. A session with its own configuration does not consult a
    registered protocol; the app has no `URLSession` at all (grep of `xFractal/`), which the comment says.
  - `GalleryBoundaries`: one measurement of a run. `GalleryBoundaries(measuring: UserDefaults)` registers the
    network boundary and reads the store's two production values (`StateStore.stateKey`, `StateStore.journalKey`: a
    struct of two `Data?`, no dictionary); `end()` waits 0.6 s on the main actor (the store's longest save debounce is
    0.5 s, `StateStore.saveJournalDebounced`), reads the two values again, unregisters, and returns the counters:
    `isolation` = how many of the two values differ (0, 1 or 2), `network` = requests refused since `begin`.
    `line` formats them: `gallery: boundaries isolation=<n> network=<n>`. Every scenario has its own suite
    (`GalleryScenario.build`), so a change of those values in `UserDefaults.standard` during the measured interval
    means a scenario (or the host app) wrote the real store. The interval is `begin` (before the first scenario) to
    0.6 s after the last one, so a debounced save a scenario scheduled lands inside it. Not seen, stated in the
    comment: a write that puts back the exact bytes, and a write later than the interval; the counter catches a
    leak, not an adversary.
- `SnapshotGalleryTests.testRenderGallery`: `GalleryBoundaries(measuring: .standard)` before the first scenario;
  after the manifest is written, prints the measurement's `line` and asserts both counters are zero. A `defer` right
  after `begin` calls the measurement's `cancel()` (unregisters the protocol; does nothing after `end()`), so a throw
  before `end()` never leaves the protocol registered for the tests that follow.
- `scripts/snapshot-gallery.sh`, after each language's test and before its import: the last `^gallery: boundaries`
  line of `test-<lang>.log` must be exactly `gallery: boundaries isolation=0 network=0`; otherwise
  `the boundary line 'gallery: boundaries isolation=0 network=0' is missing or a counter is not zero [<lang>]: <line or "no line">`
  and exit 1 (nothing imported, the logs kept, the lease released by the existing cleanup). The line is printed
  (`[en] gallery: boundaries …`); the fixed `echo "network: none"` goes.

### 4. Documents

`.claude/skills/preview-gallery/SKILL.md`: the "Not yet in this repo's scripts" paragraph and the two "see Status"
mentions describe what the scripts now do. `AGENTS.md` needs no change (it describes none of the three). The three
boxes of #10 are ticked when the pull request is opened.

## Alternatives rejected

- **The script holds the lock itself (`flock` on a descriptor, Folio PR 64) or a Python holder process (Chorelus).**
  Both replace the `lockf` wrapper to close races around signals and a caller's lease (`SIMULATOR_UDID`) held through
  the wait. Those are not in issue #10, the wrapper's signal path is covered by this repo's lifecycle tests today, and
  replacing it would rewrite the part of the script with the most tests. Left as it is; named under Risks.
- **A separate `<lock>.holder` file removed at exit.** One more file to clean on every exit path (the locked run has
  exits before its cleanup trap). The liveness check makes a stale line harmless without any removal.
- **The rendered/kept counts on the `CHECK OK` line (Folio).** The check does not know what the last import rendered;
  it would need state passed from the import. The import line knows it (Chorelus does the same).
- **`CHECK OK` counting only rendered cards.** Would change a number other documents and tests cite (26 cards) for no
  gain: the skipped lines below it name what was not rendered.
- **Keeping `network: none` as the "boundary".** It is a fixed echo: it cannot fail.

## Test plan

Red first, each test run against the unchanged code and seen failing, except the guards that pin what must not
change (`test_check_without_skipped_cards_prints_no_skipped_line`, `test_full_import_prints_no_counts`), which pass
before and after.

`scripts/test_preview_gallery.py` (python unittest):
- `test_check_names_each_skipped_card`: a manifest with two skipped entries; stdout has `CHECK OK [en]: 3 cards`, then
  `<slug> skipped: <why>` for each, in order, after the `CHECK OK` line.
- `test_check_without_skipped_cards_prints_no_skipped_line`.
- `test_partial_import_counts_rendered_and_kept`: full import of three, then a partial import of one: the line ends
  `: 1 card(s) rendered, 2 kept from earlier imports`.
- `test_partial_import_does_not_count_a_skipped_card_as_kept`, `test_first_partial_import_keeps_nothing`
  (`--lang fr`, empty folder: `1 card(s) rendered, 0 kept`), `test_full_import_prints_no_counts`.

`scripts/test_snapshot_gallery.sh` (stubs; the stub `xcodebuild test-without-building` prints
`${STUB_BOUNDARY-gallery: boundaries isolation=0 network=0}`):
- `lock_held` (changed): the lock held by `lockf … sleep`, the lock file holding a line with a live pid: exit 75, both
  messages carry that line and the real wait (`XFRACTAL_SNAPSHOT_LOCK_WAIT=1` → `1 s`).
- `lock_holder_cleared`: a run that succeeds, one that fails in the build and one that fails before it: the line
  names the run while it runs (the stubs copy the lock file mid-run) and the file is empty afterwards; also empty
  after `--shutdown`. One ended by TERM: `lock_names_running_run`.
- `lock_holder_stale`: the lock held, the file holding a line whose pid is dead (and: an empty file): exit 75,
  `holder not recorded`, the stale line not printed.
- `lock_names_running_run`: a pool run blocked in its test (`STUB_TEST_BLOCK`); a second run from a second scratch
  tree with a 1 s wait exits 75 and names the first run's pid and tree; the first run, signalled, still cleans up.
- `pool_run` (extended): the output has `[en] gallery: boundaries isolation=0 network=0`, no `network: none`.
- `boundary_missing` (`STUB_BOUNDARY=""`), `boundary_network` (`network=2`), `boundary_isolation` (`isolation=1`),
  `boundary_malformed` (`gallery: boundaries network=0`), `boundary_trailing` (a third counter), each with the pool: exit 1, the message names the line,
  no `imported`, no `CHECK OK`, the lease released once. `boundary_missing_fallback`: the same without the pool (the
  simulator is shut down).
- `boundary_per_language`: `--only x --lang en,fr` with the line missing only in the French run (the stub reads
  `-testLanguage`): English imported, the run exits 1 at French.

`GalleryTests/GalleryScenarioTests.swift` (plain tests, run with every gallery run, on the simulator):
- `testBoundaryLineIsZeroForARunThatCrossesNothing`: `begin` on a scratch suite, a scenario built through
  `GalleryScenario.build` (its own suite) changes and saves its state, `end`: the line is
  `gallery: boundaries isolation=0 network=0`.
- `testBoundaryLineCountsPendingProductionSavesAndASharedSessionRequest`: `begin(store:)` on a scratch suite standing
  in for the real store; a `URLSession.shared` request to `https://gallery.invalid/` is made (it fails with
  `notConnectedToInternet`: the protocol answers, no packet leaves), and a production `StateStore(defaults:)` on that
  same suite changes its state (the debounced production saves, no direct `set`); `end()` is called at once, with both
  saves still pending (state 0.2 s, journal 0.5 s), and returns `gallery: boundaries isolation=2 network=1`, the very
  string `testRenderGallery` prints. Without the drain wait in `end()` the count is 0 and the test fails. This is the
  violation reaching the printed counter through the measurement the real run uses; the script's rejection of such a
  string is the lifecycle tests' (`boundary_network`, `boundary_isolation`).
- `testBoundaryLineCountsOneChangedValue`: a seeded store's `clearJournal()`: `isolation=1`.
- `testCancelUnregistersTheNetworkBoundary`: after `cancel()` (twice), a `URLSession.shared` request to
  `https://127.0.0.1:9/` (this machine's discard port: nothing leaves the host) is no longer refused by the boundary
  and its count does not rise.

No new entity or field reaches a screen: the page (`index.html`) and the manifest are unchanged, so no scenario and no
before/after image.

Gates: the script tests (both commands of `AGENTS.md`); the Mac test gate (82 tests, unchanged: no file of the Mac
target changes) and the warnings gate for both targets (`gates.md`); one full `scripts/snapshot-gallery.sh --no-open`
on the final tree (the real test prints the boundary line and the script gates on it), then an `--only` run for the
partial counts, and a second run started while the first renders, for the holder message. No UI suites.

## Invariants

- Pure logic in `FractalMath.swift`/`FractalState.swift`, tested: not applicable (no app source changes; the new
  pure function is test-target code, tested there).
- Math platform-agnostic; bundle ID, product and scheme names: hold (untouched).
- No `#Preview`; every screen state a scenario: holds (no screen changes).
- `.xcodeproj` generated from `project.yml`: at risk (a new file in `GalleryTests/`); held by `xcodegen generate` and
  committing the regenerated project with it.
- `docs/appcast.xml` frozen: holds (`git diff --exit-code main -- docs/appcast.xml`).

## Risks and rollout

- **Both platforms:** only the iOS test target and the scripts change; the Mac app and `snapshot-mac.sh` are untouched.
- **Numeric precision, shader, saved state:** not touched. The isolation counter only reads the two saved-state keys.
- **Xcode Cloud:** `SnapshotGalleryTests.testRenderGallery` stays skipped without `XFRACTAL_SNAPSHOT_DIR`; the three
  new plain tests run wherever the gallery target runs. The network test needs no network.
- **Public repo:** the holder line holds an absolute checkout path, written only into the git directory at run time,
  never into a tracked file; tests use scratch paths.
- **Isolation false positive:** the hosted app itself could save its real store during the run. It does not today
  (loading does not save, `isHydrating`), and if it ever does the gate is right to fail: the host is then writing the
  user-visible store while the gallery renders.
- **Not changed, known:** a caller that passes `SIMULATOR_UDID` holds its lease through the lock wait, and the
  `lockf` wrapper's signal forwarding is as before (see Alternatives).
- **Mixed versions:** a worktree on the old script holds the lock without writing a line: the new one says
  `holder not recorded`. The old one waiting on a new holder is unchanged.

## Steps

1. **Done line** — `preview-gallery.py`: skipped lines after `CHECK OK`, rendered/kept counts on a partial import; tests.
2. **Lock holder** — `snapshot-gallery.sh`: the holder line, both messages; lifecycle tests.
3. **Boundary line** — `GalleryBoundaries.swift`, the test's line and assertion, the script's gate; plain and lifecycle tests; regenerated project.
4. **Documents** — the preview-gallery skill's Status note and mentions; this plan's status line.

## Decision left open for Jean

None.
