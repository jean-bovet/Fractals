# Issue #8: the JSON project format (`.xcproj`), without XcodeGen

Status: implemented on branch `jean-bovet/issue-8` (2026-12-07, plan revision 2), not landed. Owed: the checks by hand
(Test plan).

GitHub issue jean-bovet/xFractal#8. Move `xFractal.xcodeproj` from the property-list `project.pbxproj`
to Xcode 27.2's JSON `project.xcproj`, with synchronized folders instead of file-by-file groups, and
delete `project.yml` and every trace of XcodeGen.

## Revision history

- **Revision 2** (2026-12-07), Codex plan review round 1 (no blocker, 3 should-fix, all accepted): the docs and
  skills change in the conversion commit, so no commit leaves `/testflight` pointing at a deleted `project.yml`
  (old steps 2 and 3 merged); the before/after bundle comparison builds into two separate, fresh DerivedData
  folders; the develop skill's "project regeneration" (`SKILL.md:33`) and "the generated project" (`:52`) are in
  the list, and the final grep also looks for "regenerat" and "generated project". Round 2 (Codex): nothing found,
  `substantive: no`. Two rounds, plan accepted for implementation.
- **Revision 1** (2026-12-07): first plan, after a throw-away spike in the scratchpad (Facts).

## Problem, with evidence

- The project is generated: `project.yml` (126 lines) → `xcodegen generate` → `xFractal.xcodeproj/project.pbxproj`,
  both checked in (`AGENTS.md:17`, `AGENTS.md:88-90`, `README.md:23-28`, `README.md:131`, `RELEASING.md:20-21`).
- XcodeGen cannot write `.xcproj` (yonaskolb/XcodeGen#1655). The JSON format gives what XcodeGen was for
  (readable diffs, fewer conflicts, a file an agent can edit), so the generator goes.
- The issue's first step (maestro's `release-check` and `fleet` read `.xcproj`) is done: `maestro/bin/_xcproj.py`,
  `release-check:79-84`, `fleet:490-494`. `catalog-sync` goes through `xcodebuild` and takes either format
  (`catalog-sync:66`).
- Everything in the repo that names XcodeGen, `project.yml` or `project.pbxproj`:
  - `scripts/snapshot-gallery.sh:51` (comment) and `:387-391` (generates the project when missing or older than
    `project.yml`);
  - `scripts/test_snapshot_gallery.sh:3`, `:142` (stub `xcodegen`), `:152-157` (copies `project.yml`, fakes a
    `project.pbxproj`), `:600-613` (`generates_project` case) and wherever that case is called;
  - `AGENTS.md:17`, `:88-90`; `README.md:23-28`, `:131`; `RELEASING.md:20-21`;
    `Config/Signing.xcconfig:1` (comment);
  - `.claude/skills/develop/SKILL.md:33` (Context: "project regeneration"), `:38-39` (invariant), `:46` (code to
    search), `:52` (plan risks: "the generated project");
    `.claude/skills/develop/gates.md:137-138`;
    `.claude/skills/testflight/SKILL.md:113-114` (`git grep … project.yml`), `:127` (version bump edits
    `MARKETING_VERSION` in `project.yml`), `:153`, `:215` (`git add … project.yml`);
    `.claude/skills/release/SKILL.md:55`, `:116`; `.claude/skills/preview-gallery/SKILL.md:20`.
  - No `.gitattributes`; nothing in `Tests/`, `GalleryTests/` or `ci_scripts/` names the project file.
  - `planning/*.md` mention XcodeGen as history: left as written.

## Facts (spike, 2026-12-07, Xcode 27.2 27B52, XcodeGen 2.48.0, in a scratch copy)

1. **Conversion runs headless:** `xcodebuild -project xFractal.xcodeproj -convert-project "Xcode Project"` replaces
   `project.pbxproj` with `project.xcproj` in the bundle (no Xcode UI needed). `project.xcworkspace` and
   `xcshareddata/` (schemes, `xcodecloud/manifest.json`) stay.
2. **Groups as converted:** from today's `project.yml`, the JSON lists every file with its target membership
   (`"kind": "group"`, one entry per source file, 12.4 KB).
3. **Synchronized folders through XcodeGen:** adding `type: syncedFolder` to the three `sources` entries
   (`Tests`, `GalleryTests`, `xFractal` in both app targets) and regenerating gives
   `"kind": "folder"` entries with `target-membership` and a `membership-exceptions` list that excludes
   `Info-MAS.plist` and `Info-iOS.plist` from both app targets (they are `INFOPLIST_FILE`s, not resources, as
   today). 237 lines, 8.5 KB.
4. **The one loss:** with synchronized folders, `localizations.supported` drops to `["Base"]`; the group form keeps
   `Base, ar, de, es, fr, he, it, ja, pt-BR, tr` (XcodeGen derives `knownRegions` from the catalog file reference,
   which a synced folder no longer has; `planning/hebrew-arabic-rtl-plan.md:59-60`). `fleet` reads the app's languages
   from that list (`fleet:493-494`), so it must be restored by hand. The rest of the two conversions is identical
   except an empty `resources` phase on both test targets (harmless).
5. **Target IDs unchanged:** the four target `id`s in the JSON (`08BCBF49…`, `3394DA32…`, `394EFEC6…`, `B3B0AB43…`)
   are the `BlueprintIdentifier`s of the checked-in schemes, so the schemes keep working untouched.
6. **It builds:** `build-for-testing` of `xFractal-MAS` on the converted, synced-folder project: `** TEST BUILD
   SUCCEEDED **` (ad hoc, `CODE_SIGNING_ALLOWED=NO`).
7. **Regenerating today** changes only the two schemes (`buildArchitectures = "Automatic"` added): the checked-in
   pbxproj is current. The scheme change is not wanted (it is XcodeGen's, not the format's).
8. **Xcode Cloud** (`maestro/bin/xcode-cloud workflows xFractal-iOS`): `Default` (disabled) and `TestFlight`
   (enabled) both on "Xcode: Latest Release (27B52)", i.e. 27.2. The issue's Xcode Cloud precondition already holds.
9. Settings land in the JSON's project-level `build-settings` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`,
   `SWIFT_VERSION`, …) and per-target `build-settings`; `last-upgrade` is `27.1` (from `xcodeVersion`). No
   `DEVELOPMENT_TEAM` anywhere (signing stays in `Config/Signing.xcconfig` → git-ignored `Signing.local.xcconfig`).

## Design

The smallest path that ends with a JSON project in synchronized folders and no generator:

1. **Scripts first** (the project is in git, so nothing needs generating any more): delete the "generate the
   project" block of `scripts/snapshot-gallery.sh` (`:387-391`) and its comment (`:51`); in
   `scripts/test_snapshot_gallery.sh` drop the stub `xcodegen`, the `project.yml` copy and the fake
   `project.pbxproj` (the stub tree gets an empty `xFractal.xcodeproj/` directory, which is all the stubbed
   `xcodebuild` needs; check what the harness actually reads), and the `generates_project` case with its call.
2. **Convert, once, with XcodeGen's last run:**
   - in `project.yml`, `type: syncedFolder` on the four `sources` entries (Facts 3);
   - `xcodegen generate`, then `git checkout -- xFractal.xcodeproj/xcshareddata` (keep the schemes as committed,
     Facts 7);
   - `xcodebuild -project xFractal.xcodeproj -convert-project "Xcode Project"` (Facts 1);
   - restore `localizations.supported` to the ten entries the current pbxproj has
     (`Base, ar, de, es, fr, he, it, ja, pt-BR, tr`, Facts 4) with the Edit tool;
   - `git rm project.yml`; the commit removes `project.pbxproj` and `project.yml` and adds `project.xcproj`.
3. **Docs and skills, in the same commit as 2** (otherwise that commit leaves `/testflight`'s version bump and
   `git add` naming a deleted `project.yml`): every line listed under Problem, rewritten for a hand-edited JSON
   project:
   - `AGENTS.md`: the layout line says the project is `xFractal.xcodeproj` in Xcode 27.2's JSON format
     (`project.xcproj`), synchronized folders: a new file in `xFractal/`, `Tests/` or `GalleryTests/` joins its
     target(s) with no project edit; **Project regeneration** becomes **The project file**: edit
     `project.xcproj` (or in Xcode, 27.2 or later) and commit it; build settings Xcode recommends are kept as Xcode
     writes them.
   - `README.md`: Build from source needs Xcode 27.2 or later; no XcodeGen; the PR note asks for project changes in
     `project.xcproj`.
   - `RELEASING.md:20-21`: checked in, JSON format.
   - `Config/Signing.xcconfig:1`: "wired as the configuration file of every configuration in project.xcproj".
   - develop skill: invariant "the `.xcodeproj` is generated from `project.yml`" → "the project is the checked-in
     JSON `project.xcproj` (no generator)"; `project.yml` → `xFractal.xcodeproj/project.xcproj` in code to search;
     `:33` "project regeneration" → "the project file"; `:52` "the generated project" → "the project file";
     gates.md's **Project** bullet: a new source file needs no project edit; a project change is made in
     `project.xcproj` and committed with the step.
   - testflight skill: `:113-114` grep `xFractal.xcodeproj` alone (it already covers the JSON); `:127` and `:215`
     `MARKETING_VERSION` lives in `xFractal.xcodeproj/project.xcproj` (project `build-settings`); `:153` loses the
     xcodegen sentence.
   - release skill: `:55` `project.xcproj`; `:116` "`release-check` reads `project.xcproj`".
   - preview-gallery skill `:20`: checked in, no generation.
   - `catalog-sync` unchanged (format-agnostic).

### Reuse

No new code. The converter is Xcode's own (`xcodebuild -convert-project`); the synchronized folders come from
XcodeGen's `syncedFolder`, run once; maestro's `_xcproj.py` already reads the result for `release-check` and `fleet`.

## Alternatives rejected

- **Convert in the Xcode UI** (the issue's wording) and turn groups into folders by hand ("Convert to Folder"):
  same result, not reproducible, needs Jean at the Mac. The command line does both (Facts 1, 3).
- **Convert the group form and hand-edit `files` into folder entries:** more hand editing than restoring one
  language list; same end state.
- **Keep groups** (no synchronized folders): the issue asks for folders, and folders remove the per-file
  bookkeeping XcodeGen used to do.
- **Keep XcodeGen alongside** (generate pbxproj, convert in a script): a generator for a format it cannot write;
  the issue drops it.

## Test plan

No logic changes, so no new XCTest (TDD does not apply: no behaviour to make red). The checks prove the
converted project builds the same apps:

1. **Same build settings:** before step 2, dump `xcodebuild -showBuildSettings -json -project xFractal.xcodeproj
   -target <t> -configuration <c>` for the four targets × Debug/Release (and `-sdk iphonesimulator` for the two iOS
   targets) into the scratchpad; after the conversion, dump again and diff. Expected: identical but for path-like
   values that differ by nothing meaningful; any other difference is explained in the step's commit or fixed.
2. **Same bundle contents:** build `xFractal-MAS` (macOS) and `xFractal-iOS` (simulator) before and after, each
   into its own new, empty DerivedData folder (`<scratch>/dd-before`, `<scratch>/dd-after`, never the worktree's
   `.build/DerivedData`, so no stale resource can make the comparison pass); diff `find xFractal.app | sort`
   (relative paths). Expected identical: `Localizable` `.lproj`s for all nine languages,
   `Assets.car`, the icon, `PrivacyInfo.xcprivacy`, `default.metallib`, and no `Info-*.plist` copied as a resource.
3. **Gates (gates.md):** the Mac test gate (`build-for-testing` + `test-without-building`, 82 tests, one skipped)
   and the warnings gate, on every step.
4. **Scripts:** `scripts/test_snapshot_gallery.sh` and `python3 -m unittest discover -s scripts -p
   'test_preview_gallery.py'` pass after step 1.
5. **Gallery:** a full `scripts/snapshot-gallery.sh` run ends `CHECK OK` after step 2 (it builds `xFractal-iOS`
   and `xFractalGalleryTests` from the JSON project; the screens must not change).
6. **Catalog:** `catalog-sync --check` reports "catalog unchanged" after step 2 (it builds both apps from the JSON
   project).
7. **maestro reads it:** `release-check` from the worktree prints xFractal's version 2.3 and its families, and
   `fleet`'s language reading (`_xcproj.known_regions`) of the new file lists the nine languages (a one-line
   `python3 -c` against `_xcproj.py`).
8. `xcodebuild -list -project xFractal.xcodeproj` names the four targets and the schemes `xFractal-MAS` and
   `xFractal-iOS`.

By hand (owed, Jean): open the project in Xcode 27.2 and check the navigator shows the three folders; the next
Xcode Cloud TestFlight build after landing succeeds (nothing local can run Xcode Cloud).

## Invariants

- Scheme names `xFractal-MAS`, `xFractal-iOS`: **hold** (schemes untouched; target IDs unchanged, Facts 5).
- Product `xFractal`, bundle ID `ch.arizonasoftware.xfractal` for both apps: **hold** (same settings; test plan 1).
- "The `.xcodeproj` is generated from `project.yml`": **retired by this issue**, replaced by "the project is the
  checked-in JSON `project.xcproj`" in AGENTS.md and the develop skill (step 3).
- Pure logic tested, math platform-agnostic, no `#Preview`: **not applicable** (no Swift change).
- `docs/appcast.xml` frozen: **not applicable** (untouched).
- Versions not bumped: **hold** (`MARKETING_VERSION` 2.3, `CURRENT_PROJECT_VERSION` 204 carried as they are).
- Public-repo hygiene: **holds**: no team ID in the JSON (Facts 9); the step checks the diff for `/Users/`, emails.

## Risks and rollout

- **Xcode Cloud:** workflows already on Xcode 27.2 (Facts 8); `ci_post_clone.sh` never named the project file.
  Risk: Xcode Cloud's "Latest Release" moving does not matter (27.2+). Checked on the first TestFlight build after
  landing (owed).
- **Both platforms:** both app targets come from one synchronized `xFractal/` folder with the two plist
  exclusions; test plan 2 compares both bundles.
- **Saved state, numeric precision, the shader:** not touched.
- **Older Xcode:** opening the project now needs Xcode 27.2 or later (README says so). Jean's Mac and Xcode Cloud
  have it.
- **Undo:** revert the conversion commit (restores `project.pbxproj` and `project.yml`).
- **Issue closing:** the last commit says `Refs #8`, not `Closes`: the Xcode Cloud check after landing is owed.
  Tick the finished boxes on the issue and comment what is left; close it after the first green Xcode Cloud build.

## Decisions taken

1. **Command-line conversion**, not the Xcode UI: reproducible, verified in the spike.
2. **Synchronized folders via XcodeGen's `syncedFolder`** before converting, then the language list restored by
   hand: the fewest hand edits (Facts 3-4).
3. **Keep the committed schemes** (discard XcodeGen's `buildArchitectures` line): not part of the format change.
4. **Leave `last-upgrade: 27.1`** as converted; Xcode updates it when Jean accepts its recommended settings, which
   is then committed like any project change.
5. **No `.gitattributes`**: none exists, and the JSON diffs as text already.
6. **Leave `planning/*.md` as written** (history), even where they name XcodeGen.
7. **Remove the gallery script's project generation** rather than replace it with a "project missing" check: the
   project is in git, so a checkout always has it.
8. **Plan file name** `planning/issue-8-plan.md`.

## Decision left open for Jean

None.

## Steps

1. **Gallery scripts without XcodeGen** — drop the project generation from `scripts/snapshot-gallery.sh` and its
   stubs and test case from `scripts/test_snapshot_gallery.sh`; both script test suites green; Mac test gate.
2. **Convert to JSON, synchronized folders, drop `project.yml`, docs and skills** — Design 2 and 3 in one commit;
   test plan 1-8. Commit: `project.pbxproj` and `project.yml` removed, `project.xcproj` added, docs and skills
   updated; `git grep -n -i -e xcodegen -e project.yml -e pbxproj -e "generated project" -e "project regenerat"
   -- ':!planning'` returns nothing; `Refs #8`.
