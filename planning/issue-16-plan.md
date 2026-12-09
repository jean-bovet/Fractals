# Issue #16: move the privacy policy to jean-bovet.ch and fix its Network access text

Status: plan revision 3 (2026-12-09), not implemented.

GitHub issue jean-bovet/xFractal#16. The privacy policy moves from GitHub Pages to
`https://jean-bovet.ch/xfractal/privacy/`, its "Network access" section is corrected to cover the Mac App Store
app, and this repository's links and release flow point at the new address. No Swift code changes.

## Revision history

- **Revision 3** (2026-12-09), Codex plan review round 2, on revision 2's diff (no blocker, 3 should-fix and 1
  simpler, all accepted, all about the landing command): `README.md` must hold the exact line `Privacy policy:
  <URL>`; the release skill is checked for all its edits (the new address at least twice, `docs/privacy.html`
  named once only, as the pointer); `release-check` must also exit 0; the literal checks use `git grep -F`. No
  third round: nothing open is a blocker. Two rounds ran, both by Codex.
- **Revision 2** (2026-12-09), Codex plan review round 1 (no blocker, 2 should-fix, both accepted): the landing
  command now checks each changed file for what it must hold (the link in `docs/index.html` and `README.md`, the
  pointer's refresh, canonical and visible link, the release skill's `--privacy-url`) and runs `release-check`;
  the gate on the deployed page asserts HTTP 200 itself, not only a successful `curl`.
- **Revision 1** (2026-12-09): first plan.

## Problem, with evidence

- The policy is `docs/privacy.html`, served by GitHub Pages at `https://jean-bovet.github.io/xFractal/privacy.html`
  and set as the App Store page's privacy policy URL (`.claude/skills/release/SKILL.md:250`). The owner's rule is
  that every privacy policy answers over https on jean-bovet.ch. `https://jean-bovet.ch/xfractal/privacy/` answers
  404 today (checked 2026-12-09); the other apps' policies are there (`/bchess/privacy/`, `/photofilter/privacy/`, …).
- `docs/privacy.html:26` says only "The iPhone and iPad app makes no network connections": the Mac App Store app
  is not covered. `docs/privacy.html:27` describes "the Mac version downloaded from GitHub" as a current product,
  while that 1.0 download is closed and only its installed copies still read the frozen `docs/appcast.xml`
  (`RELEASING.md:42-50`).
- The apps make no network call: `git grep -nE "URLSession|https?://" -- 'xFractal/*.swift' 'xFractal/*.metal'`
  prints nothing.
- Links to the policy in this repository: `docs/index.html:22` (relative `privacy.html`), and the release skill
  (`.claude/skills/release/SKILL.md:17`, `:171`, `:250`, `:308`). `README.md` has no link to the policy today, and
  the app itself has none (same `git grep`).
- Not already done: `origin/main` (f6089d7) is this branch's base and holds none of the above.

## Design

Two pull requests, one per repository. The text lives in one place only, the website.

### PR A — the website (jean-bovet.ch's own repository, private, listed in maestro's `repos.yaml`)

A small pull request of three files, following that repository's own `AGENTS.md` (gates: `npm run build`,
`npm run lint`, `npm run typecheck`, a local preview in light and dark mode).

1. `src/app/xfractal/privacy/page.tsx`, new: one English page, copied in shape from the single-language pages
   already there (`src/app/starcade/privacy/page.tsx`, `src/app/photofilter/privacy/page.tsx`: `Metadata` with the
   canonical `https://jean-bovet.ch/xfractal/privacy/`, the styles of `src/app/unit/Unit.module.css`, the nav line,
   the title, the meta line). No new component, no new style.
2. `src/app/privacy/shared.ts`: one `APP_POLICIES` row, `{ name: 'xFractal', href: '/xfractal/privacy/' }`, in
   alphabetical order (last), so the site's own privacy page lists it.
3. `src/app/sitemap.ts`: `"/xfractal/privacy/"` added to the list of paths.

The page's text is today's `docs/privacy.html`, unchanged except the meta line and the "Network access" section:

- Meta line: `xFractal for iPhone, iPad and Mac · Effective <day the pull request is written, e.g. 9 December 2026>`.
- Lede, unchanged: "xFractal does not collect, store or share any personal data. There are no accounts, no
  analytics, no advertising and no tracking."
- "Data stored on your device", unchanged.
- "Network access", new text:
  > xFractal for iPhone, iPad and Mac, from the App Store, makes no network connection of its own. The App Store
  > keeps it up to date.
  >
  > Version 1.0 for the Mac was also offered as a download from GitHub. That download is no longer updated.
  > Copies of it that are still installed check for updates by fetching a small file from
  > `jean-bovet.github.io` (GitHub Pages). That file is frozen and never announces a new version. The request
  > sends only the standard information any web request includes (such as your IP address and the app version).
  > No system profile or personal information is sent.
- "Contact", unchanged (the same public address and the link to the GitHub repository).

Jean lands PR A and deploys the site (`npm run deploy` is his call in that repository). PR A is complete on its own:
nothing in it depends on PR B.

### PR B — this repository (the workspace branch)

It lands only after PR A is deployed (see Order).

1. `docs/privacy.html` becomes a short pointer page that stays published for ever: same `<head>` style, a
   `<link rel="canonical">` and a `<meta http-equiv="refresh" content="0; url=https://jean-bovet.ch/xfractal/privacy/">`,
   and a body of one heading and one sentence, "The xFractal privacy policy is now at
   https://jean-bovet.ch/xfractal/privacy/" (a link), so a browser that ignores the refresh still shows where to go.
   The old address keeps answering 200 until, and after, the App Store page changes.
2. `docs/index.html:22`: the link becomes `https://jean-bovet.ch/xfractal/privacy/`.
3. `README.md`: one line after the App Store paragraph (line 13-15), "Privacy policy:
   <https://jean-bovet.ch/xfractal/privacy/>" (the issue names `README.md`; it has no link today).
4. `.claude/skills/release/SKILL.md`:
   - `:17` — the policy is `https://jean-bovet.ch/xfractal/privacy/`, its source is in the website's repository;
     `docs/privacy.html` is a pointer to it and is never deleted.
   - `:171` — the question names "the privacy policy on jean-bovet.ch" instead of `docs/privacy.html`.
   - `:250` — `--privacy-url https://jean-bovet.ch/xfractal/privacy/`. This `metadata` call runs for both platforms
     at every release (§6), so the next release sets the new address in every locale with no extra step, and
     `app-store check` then verifies it answers 200. Nothing is written to App Store Connect before that.
   - `:308` — a changed policy is edited in the website's repository and deployed there. After these edits the
     skill names `docs/privacy.html` once only (`:17`, as the pointer), which the landing command counts.
5. `RELEASING.md`: two lines after line 40 saying where the policy is published and that `docs/privacy.html` is a
   pointer that stays. `.claude/skills/develop/SKILL.md:48`: "the privacy page" becomes "the pointer to the privacy
   page".

`docs/appcast.xml` is not touched.

### Order (how both pull requests fit together)

1. PR A is written, checked and handed to Jean; PR B's branch is prepared at the same time but not landed.
2. Jean lands PR A and deploys the site.
3. Gate for PR B: `https://jean-bovet.ch/xfractal/privacy/` answers 200 and holds the new sentence (commands under
   Test plan). Until it does, PR B is not landed: its pointer would send the App Store's readers to a 404.
4. Jean lands PR B; GitHub Pages publishes the pointer and the new link. The issue's "done when" holds from here.
5. At the next App Store release, `/release` §6 sets the new privacy URL (step 4 of PR B). Whoever runs that
   release closes the issue.

Between steps 2 and 4 both pages answer, the old one with the old text: harmless. If PR A is deployed and PR B is
delayed, nothing is broken.

## Alternatives rejected

- **Keep the full, corrected text in `docs/privacy.html` too until the release.** Two copies of a legal text that
  can drift, and a second clean-up step to remember at the release. The pointer keeps the old address answering,
  which is what the issue asks.
- **Delete `docs/privacy.html` after the release.** The App Store pages of versions already installed, and any
  outside link, keep the old address; a pointer costs nothing.
- **Change the App Store privacy URL now** (`app-store metadata`). The issue says at the next release, through the
  release flow; `app-store` writes run only as the release skill says.
- **A French, German or Italian page.** The policy has always been English only; translating it is a separate
  request, not this issue.
- **A redirect in the website's hosting config from a `/xFractal/privacy.html` path.** Nothing links to such a
  path; the old address is on another host.

## Test plan

No Swift, shader, catalog or project change: no unit test applies, and no build runs for PR B (its files are static
pages and documentation). The checks are commands, each one-line:

- PR A, in the website's repository: `npm run build && npm run lint && npm run typecheck`, then
  `npx serve out` and open `/xfractal/privacy/` and `/privacy/` (the list shows xFractal), light and dark.
  `grep -c "no network connection of its own" out/xfractal/privacy/index.html` prints 1;
  `grep -c "xfractal/privacy" out/sitemap.xml` prints 1.
- After the deploy (the gate of Order step 3), with `U=https://jean-bovet.ch/xfractal/privacy/`:
  `curl -sS -o /dev/null -w '%{http_code}' "$U"` prints exactly `200` (no redirect followed), and
  `curl -fsS "$U" | grep -c "no network connection of its own"` prints 1.
- PR B: `git diff --check`; `git grep -n "jean-bovet.github.io/xFractal/privacy" -- . ':!planning'` prints
  nothing; `git grep -n "privacy.html" -- docs/index.html README.md` prints nothing;
  `git diff --quiet main -- docs/appcast.xml` (the frozen file is untouched);
  `~/GitHub/maestro/bin/release-check` prints no `PROBLEM` line (retired domains, email addresses; it prints
  `0 problem(s)` on `main` today). Each changed file is also checked for what it must hold: the new address as
  the link in `docs/index.html`, in `README.md` and in the release skill's `--privacy-url`, and in
  `docs/privacy.html` the refresh, the canonical link and the visible link.
- After PR B is on `main` and GitHub Pages has published: `curl -fsS -o /dev/null -w '%{http_code}'
  https://jean-bovet.github.io/xFractal/privacy.html` prints 200, and the page opened in Safari lands on the new
  address.
- By hand, once: read the published page against the text above (a legal text; nothing automatic judges it).

Landing command for PR B, on one line (run from the worktree root; it fails until PR A is deployed):

`U=https://jean-bovet.ch/xfractal/privacy/; K=.claude/skills/release/SKILL.md; git diff --check && ! git grep -nF "jean-bovet.github.io/xFractal/privacy" -- . ':!planning' && ! git grep -nF "privacy.html" -- docs/index.html README.md && git grep -qF "href=\"$U\"" -- docs/index.html && git grep -qF "Privacy policy: <$U>" -- README.md && git grep -qF "http-equiv=\"refresh\" content=\"0; url=$U\"" -- docs/privacy.html && git grep -qF "rel=\"canonical\" href=\"$U\"" -- docs/privacy.html && git grep -qF "<a href=\"$U\"" -- docs/privacy.html && git grep -qF -e "--privacy-url $U" -- $K && test "$(grep -cF "$U" $K)" -ge 2 && test "$(grep -cF "docs/privacy.html" $K)" = 1 && git diff --quiet main -- docs/appcast.xml && R=$(~/GitHub/maestro/bin/release-check) && ! printf '%s\n' "$R" | grep PROBLEM && test "$(curl -sS -o /dev/null -w '%{http_code}' "$U")" = 200 && curl -fsS "$U" | grep -qF "no network connection of its own" && echo LANDING OK`

The pointer page is written to match it: `<link rel="canonical" href="…">`, `<meta http-equiv="refresh" content="0; url=…">`
and `<a href="…">`, attributes in that order.

## Invariants

- Pure logic in `FractalMath.swift` / `FractalState.swift`, platform-agnostic math, no `#Preview`: not applicable
  (no Swift change).
- Bundle ID, product name, scheme names, the JSON project file: not applicable (untouched).
- `docs/appcast.xml` frozen: holds; the landing command checks it is unchanged.
- No version bump, nothing written to App Store Connect: holds; the URL changes only inside the next `/release`.
- Public repository: at risk, held by naming the website's repository only as "the website's repository" in
  every file of PR B and in this plan (it is private), and by adding no address or path of the owner's Mac.

## Risks and rollout

- **PR B landed before the site is deployed**: the pointer would lead to a 404 from the App Store page. Held by
  the gate in Order step 3, which is part of the landing command.
- **The refresh pointer and Apple**: the App Store page keeps the old URL until the next release; it answers 200
  and forwards at once, with a visible link as a fallback. At the release the URL becomes the page itself.
- **Both platforms, numeric precision, saved state, the project file, Xcode Cloud**: not touched.
- **The website's sitemap and policy list** change in PR A only; no other page of the site changes.

## Decisions taken

- The pointer page instead of a second copy of the text (one source, see Alternatives).
- The address is `https://jean-bovet.ch/xfractal/privacy/`: the site's pattern, `/<app>/privacy/`, lower case,
  trailing slash.
- The date line reads "Effective <date>", the wording of every policy on the site, instead of "Last updated".
- English only, as today.
- xFractal is added to the site's policy list and sitemap, as the other released apps are.
- `README.md` gains a link, since the issue names it and it had none.
- PR B's commit says `Refs #16`, not `Closes #16`: the App Store URL is still owed at the next release. PR B's
  author ticks nothing away silently: a comment on the issue names what is owed, and the release closes it.
- The site's project card that still offers the 1.0 download (`src/app/projects/ProjectResurrection.tsx:52`) is
  left alone: not this issue. Noted for Jean.

## Decision left open for Jean

None.

## Steps

1. **Website page (PR A)** — the three files in the website's repository, its gates, the pull request; Jean lands
   and deploys.
2. **This repository (PR B)** — the pointer page, the links, the release skill, `RELEASING.md`; lands after step 1
   is live; a comment on the issue names the App Store URL as owed at the next release.
