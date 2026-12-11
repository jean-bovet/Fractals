# Issue #20: preview gallery in line with the shared reference (test region, partial check, lock holder)

Revision 2 (after the implementation review: pattern terms normalised, the cleanup's signal window). Planned and approved by the agent on its own (the maintainer was unreachable for the day); decisions taken
are listed below for review at landing.

## Problem

- The shared `preview-gallery` reference now makes the test region a repo fact (`US` by default) and splits the check:
  an `--only` run ends with a **partial check** of what it rendered (`CHECK OK [en] (partial): <n> cards`), so it passes
  in a fresh worktree; the full check follows a full render. Today `scripts/preview-gallery.py --check` always covers
  every scenario, so `/develop`'s landing gate (an `--only` run in a fresh worktree) fails until a full gallery exists
  (`.claude/skills/develop/gates.md`, Gallery).
- The gallery lock is a bare `lockf` run in the background by a wrapper that forwards signals
  (`scripts/snapshot-gallery.sh`, the lock block). A HUP or TERM to the whole process group (a closed terminal, a stopped
  session) kills `lockf` at once, so the lock is free while the run's cleanup (the lease release) still runs. The skill
  copy marks the holder process as owed.

## Design

- `preview-gallery.py --check --only PATTERN [--platform iphone|ipad|duo]`: the manifest is filtered with the snapshot
  test's own rule (`SnapshotGalleryTests.testRenderGallery`: comma-separated terms, trimmed and lowercased, a term in the
  lowercased name or in the slug); every existing rule then runs on those entries only; an image on disk counts only when
  it belongs to a named scenario. The page keeps every card. A pattern naming no scenario fails. `--platform` names the
  device gallery (`previews/<lang>/`, `previews/ipad/<lang>/`, `previews/duo/<lang>/`), leaving a `PREVIEW_GALLERY_OUT`
  that already ends in the device folder as it is (what `snapshot-gallery.sh` exports).
- `snapshot-gallery.sh`: a full run keeps `--check`; an `--only` run calls the partial check with its pattern and device,
  for every language it renders. An `--only artwork` run renders no card and says so instead of checking.
- `scripts/gallery-lock.py`, the holder: takes the flock (waits, then exits 75 naming the holder, same messages as today),
  runs the script as its child, passes INT/TERM/HUP on as TERM, keeps the lock until the child has ended, then empties the
  holder line and exits with the signal's status (130/143/129) or the child's. The lock descriptor is not inherited, so
  an orphaned `xcodebuild` never holds it; a KILLed script frees it at once. The script becomes the holder with `exec`
  (same pid: `caffeinate -w` and a caller's signal still find it).
- The script's cleanup takes an INT/TERM/HUP within 2 s of its start for a copy of the first signal and ignores it: a
  group signal reaches it more than once (directly, through the holder, and bash may run a pending trap again), and a
  copy must not cut the lease release short. A later signal stops the cleanup, so a hung one can still be ended.
- The `--only` pattern is normalised as the test reads it (terms split at commas, trimmed, lowercased): no term is a
  full run with the full check; only the exact term `artwork` skips the check.

## Alternatives rejected

- Keep `lockf` and only stop forwarding: `lockf` still dies with the group.
- A flock held on a descriptor of the script itself (another repo's choice): its children inherit the descriptor, so an
  orphaned `xcodebuild` would keep the lock after a KILL.

## Test plan

- `scripts/test_preview_gallery.py`, `PartialCheckTests` (11): fresh folder passes; scenarios the pattern does not name
  are ignored (the full check fails the same folder); named scenarios judged by every rule (a blank render); a named
  scenario without images fails; case-blind names and slugs; strays only of named scenarios; no match fails; the page
  keeps every card; `--platform`; an unknown platform refused; the full line has no partial mark.
- `scripts/test_snapshot_gallery.sh`: `pool_only_fresh`, `pool_only_beside_a_gallery`, `pool_only_check_fails`,
  `pool_only_artwork`, `pool_ipad_only`, `pool_run` (full check line), `lock_kept_through_cleanup` (HUP and INT to the
  group: red on the old script), `lock_freed_on_kill`, and after the review `pool_only_no_term`, `pool_only_art_work`,
  `lock_wait_signalled`, `cleanup_second_repeat`; `PartialCheckTests` gains the no-term case. The stub test writes real 8 x 8 PNGs for `--only` runs; the pixel
  helper is compiled once per run of the file.
- A real `scripts/snapshot-gallery.sh --only julia --no-open` in this fresh worktree ends with the partial check.
- Landing command: the whole Mac suite and the warnings gate (`gates.md`), plus both script suites above.

## Steps

1. **Partial check** — `preview-gallery.py` and its contract tests.
2. **Gallery script** — the partial check for `--only` runs, the lock holder, the lifecycle tests.
3. **Docs** — the skill copy (region, partial check, holder), `gates.md`, `AGENTS.md`.

## Decisions taken

- A pattern that names no scenario fails the partial check (a typo must not pass a gate); `--only artwork` alone is the
  one run with no card, and the script says so instead of checking.
- Every `--only` run uses the partial check, the store-capture language runs included (they render only the slides'
  captures).
- During the first 2 s of the cleanup, repeated INT/TERM/HUP are ignored (copies of the first); after that one stops it.
  The lease release has no deadline of its own (as before).
- Test region stays `US` (no change in behaviour): recorded as the repo fact.

## Decision left open

None.

## Review rounds

- Implementation, round 1 (`reviewer: codex`): accepted the two pattern edge cases (a pattern of only commas or spaces
  skipped the check; `art work` matched the artwork exemption), the escape from a hung cleanup (the window above
  replaces "ignore every repeat"), and a test of a signal during the lock wait (`lock_wait_signalled`). Rejected: "let
  the holder alone clear the line" (the run still writes its own pid there, and clearing twice is harmless); a
  deterministic test of a signal between the lock and `Popen` (no seam to stop there; the handler records it and
  passes it on once the child exists). No blocker left, so no second round.
