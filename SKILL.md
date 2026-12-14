---
name: release-channels
description: Set up versioning, build numbers, test → beta → stable release channels, beta testing with an in-app opt-in, automated releases, in-app updates and a proper About page for any app (macOS, Windows, Electron, iOS, Android, web, CLI). Use this whenever the user wants to add or fix versions, version numbers, build numbers, a beta program, beta testers, TestFlight, pre-releases, release channels, release automation, a release workflow, promotions between branches, auto-update / Sparkle / "check for updates", a changelog-driven release, or an About screen / About page in settings — even if they only mention one piece ("add a beta toggle", "how should I number versions", "make an about page", "ship releases from CI").
---

# Release channels

A reusable release system: **every change flows test → beta → stable, each step is a branch, pushing to a branch is the release, and the app knows which channel it is.** It was first built for Slashlight (a macOS menu bar app, Sparkle updates, GitHub Actions) and is written here so it fits any app.

Work through the steps in order. Each step says what to decide and why. Bundled files:
- `references/platforms.md` — how each step maps to macOS/Sparkle, Windows, Electron, iOS, Android, web, CLI/libraries, browser extensions. Read only your section.
- `references/github-workflows.md` — ci.yml, release.yml, promote.yml, dependabot.yml templates.
- `references/about-page.md` — the About page checklist with the reason for each item.
- `scripts/next-version.sh`, `scripts/build-number.sh`, `scripts/setup-release-channels.sh`, `scripts/import-signing-identity.sh` (macOS), `scripts/appcast-add.py` (Sparkle only) — copy into the project's `scripts/` and run from there (tested; don't rewrite them).

## The model (keep these four ideas intact on every platform)

1. **Branches are channels.** `test` (newest work, internal), `beta` (opt-in testers), `main` (everyone). Feature PRs land on `test`; a *promotion PR* moves `test → beta → main` with a **merge commit**, so the branches always share history and never conflict. Pushing to `beta` or `main` publishes a release automatically. Nobody tags by hand.
2. **Each channel is visibly its own build.** Local and test builds get a different app name, ID, data folder and a visible badge, so they can be installed next to the real app and nobody confuses them. Beta and stable share one identity, so a beta user updates in place to the next stable.
3. **Version numbers say the channel; build numbers say the code.** Version is `CORE.STABLE.MINOR`: stable releases always end in `.0`, betas never do. Build number = how many PRs have landed on `test`, so "beta build 214" is exactly "test build 214".
4. **One update feed, filtered by the app.** All releases go into one feed; beta items are marked. A single setting, "Join the beta program", decides whether the app sees them. Leaving the beta never downgrades.

Why this shape: testers and real users get different builds without separate repos or manual tagging, a release is always traceable to the exact test build that was checked, and stable releases can't happen by accident (they wait for an approval).

## Step 0 — Survey before changing anything

Find out, from the repo first and the user only for gaps:
- Platform and distribution: Mac app outside the App Store? App Store / TestFlight? Play Store? Electron? Web app? CLI or library published to a registry?
- Where it's hosted and how CI runs (GitHub Actions assumed in the templates; translate if not).
- What exists already: version source of truth, tags, changelog, CI, signing, an updater, a settings screen.
- Whether the app can update itself (desktop apps outside stores) or a store/registry does it.

Then pick the matching section in `references/platforms.md`. It maps each of the four ideas to that platform (for example: on iOS the beta channel is TestFlight and the update feed is the App Store; on the web "channels" are deploy targets and the beta toggle is a cookie/flag).

Tell the user the plan in a few lines (which branches, which identities, where the feed lives, what needs a secret) before writing code. Branch protection, secrets and environments are changes to their GitHub repo — confirm before running the setup script.

## Step 1 — Branches and protection

- Create `test` and `beta` from `main`; make `test` the default PR base.
- Rules: `test` allows squash/rebase (linear history, one commit per PR → build numbers count PRs). `beta` and `main` allow **merge commits only** (promotions). All three: PR required, CI check required, no force-push, no delete. Signed commits if the user already signs.
- Environments: `beta` (no gate) and `stable` (**required reviewer = the user**), so every stable release waits for a click.
- Allow Actions to open PRs (needed by the promote workflow).
- `scripts/setup-release-channels.sh owner/repo` does all of this idempotently with `gh api` (`SIGNED=1` requires signed commits; `FEED=1` also creates a `gh-pages` branch with an empty **Sparkle** appcast, so use it only for Sparkle/WinSparkle apps).
- Plan limits: on a personal account, rulesets and environment required reviewers work only for **public** repos unless the user has GitHub Pro (or the repo is in a paid org). For a private repo on a free plan, say so in Step 0; fall back to classic branch protection where allowed, and replace the `stable` approval with a manual `workflow_dispatch` release.

Hotfixes: `hotfix/*` → PR into `main` → then back-merge `main → beta` and `beta → test`.

## Step 2 — Channel identity

Define channels `local | pr | test | beta | stable` and give the build script a `CHANNEL` input that sets:

| Channel | Built by | Name | ID | Visible marker | Updates itself |
|---|---|---|---|---|---|
| local | dev machine | "App Dev" | `<id>.dev` | badge `DEV` + commit | no |
| pr / test | CI | "App Test" | `<id>.test` | badge `TEST <build>` / `PR #n` | no |
| beta | release on `beta` | "App" | `<id>` | tag "Beta · build n" | yes, beta feed |
| stable | release on `main` | "App" | `<id>` | none | yes |

CI also builds pushes to `beta`/`main`, labelled with that channel, to prove the release will build; only the release workflow publishes.

Bake the facts into the build (Info.plist keys, env vars, a generated `build-info.json`, compile-time defines — whatever the platform uses): **channel, version, build number, short commit, PR number**. Then add one small `BuildInfo` module in the app that reads them and exposes:
- `channel`, `version`, `buildNumber`, `commit`
- `isPreview` (local/pr/test)
- `tag` — human label: "Local build · a1b2c3d", "PR #12 · on test 210", "Test · build 214", "Beta · build 214", nil for stable
- `badge` — short marker for dock/taskbar/app icon/title: `DEV`, `PR`, `TEST 214`, nil otherwise
- `fullVersion` — `0.4.6 (build 214)`, plus `· beta`/`· test` and the commit for preview builds. This exact string goes in About, menus, bug reports and feedback emails.

A missing value means "local", never "stable": a hand-run binary must not pretend to be a release. In apps with several processes (Electron main/renderer, web server/client), read the facts once in the privileged process and pass them to the UI (preload/IPC, an endpoint), so every surface shows the same string.

## Step 3 — Version numbers

Create a `VERSION` file in the repo root (e.g. `0.1.0`; the script stops without it) and copy `scripts/next-version.sh`. `VERSION` stays the single source of truth; ecosystems with their own version field (package.json, build.gradle, Cargo.toml) get the computed number written in by the build/release job (`npm version "${TAG#v}" --no-git-tag-version`), never committed by hand. Local builds use `<VERSION>-dev`. Rules:
- push to `beta` → `v X.Y.(Z+1)` from the newest tag of any kind (v0.4.1, v0.4.2…); betas never jump ahead of an unreleased `VERSION`
- push to `main` → `v X.(Y+1).0` (v0.5.0)
- `VERSION` is a floor; set it to an unreleased number (`1.0.0`) and the next stable is exactly that, while betas before it stay on the old train (0.5.3, 0.5.4 → 1.0.0 → 1.0.1). Change it only for a deliberate jump.
- nothing changed since the last matching tag → print nothing → no release.
- a manual `v*` tag still works: one with a hyphen or not ending in `.0` is a pre-release.

If the project already follows strict SemVer with `-beta.N` pre-release suffixes (libraries, registries that sort them), keep SemVer and map beta to `X.Y.Z-beta.N` instead — say so in Step 0. For apps, the `.0`-means-stable scheme is simpler and sorts correctly in every updater.

## Step 4 — Build numbers

Use `scripts/build-number.sh`: the length of `test`'s **first-parent** history up to the newest `test` commit that HEAD contains.
- each PR merged into `test` adds one; promotions add nothing, so beta/stable keep their test build's number; PR builds show the number of the `test` they're based on.
- monotonic by construction, which updaters and stores need (Sparkle compares it, App Store/Play reject reuse).
- CI must check out with full history (`fetch-depth: 0`).
- Stores that already used larger numbers: add a fixed offset once, never reset.

## Step 5 — CI and release workflows

Templates in `references/github-workflows.md`:
- **ci.yml** — every push/PR: build, test, build the app with `CHANNEL=pr|test`, smoke-check the artifact, upload it. This is how testers get test builds.
- **release.yml** — on push to `beta`/`main` and tags `v*`. A cheap *plan* job picks tag + channel (empty → skip). The *release* job runs in environment `beta` or `stable` (stable waits for approval), fails early if signing/update secrets are missing, tests, builds with the channel, signs, publishes the release (`--prerelease` for beta), updates the feed. Concurrency group `release`, never cancelled.
- **promote.yml** — manual, with a dropdown: `test → beta`, `beta → main`, `main → beta (back-merge)`, `beta → test (back-merge)`. Skips if nothing is ahead or a PR is open; the PR body lists the commits. Merge with **Create a merge commit**.

Pin third-party actions by SHA. Point Dependabot at `test`.

Release notes: `--generate-notes` (PR titles since the last tag) is the default. If the repo keeps a `CHANGELOG.md` (Keep a Changelog, `## [Unreleased]` on top), pass that section as `--notes-file` for stable releases instead, and rename `Unreleased` to the version in the `beta → main` promotion PR.

## Step 6 — In-app updates and the beta toggle

Only for apps that update themselves (desktop outside stores). Store and web apps get the equivalent from `references/platforms.md`.
- One feed (Sparkle appcast, electron-updater `latest*.yml` on GitHub Releases, a JSON manifest…), hosted somewhere static (GitHub Pages on a `gh-pages` branch, or the releases themselves). Beta items are marked (`<sparkle:channel>beta`, the GitHub `prerelease` flag).
- Updates are verified: Sparkle/WinSparkle by an EdDSA update key whose public half ships in the app; electron-updater by the sha512 in `latest*.yml` plus the code signature. See the platform section.
- The updater runs only in beta/stable builds (gate on the channel, or on the update key being present), so local and test builds never replace themselves.
- Settings → General → **Updates** section, in this order:
  1. "Automatically install updates" (default on)
  2. "Join the beta program" — caption: "Get new features early. Leaving keeps you on the beta until a newer stable version ships."
  3. "Version <fullVersion>" with a **Check for Updates…** button
  Disable the section with a one-line reason when the updater isn't running ("App Test doesn't update itself: install a newer build").
- Toggling beta re-checks soon, so joining offers the newest beta right away.
- Never downgrade on leaving beta. Stable bumps the middle number, so the next stable is always higher than any beta before it.
- Before installing an update, persist `updateInstalling = true`; on next launch clear it. This tells "updated" apart from "reinstalled" (see Step 8).
- Also expose "Check for Updates…" in the app/tray menu.

## Step 7 — Signing

- **macOS:** sign every build with a **stable identity**, even a self-signed one if the user has no Developer ID. macOS remembers permissions per signing identity; ad-hoc signatures make every update look like a new app. `scripts/import-signing-identity.sh` loads the `.p12` secret into a temp keychain in CI.
- **Windows:** a real Authenticode cert or nothing. A self-signed one gains nothing with SmartScreen and can make updaters that check the publisher reject updates. Unsigned: document SmartScreen's "More info → Run anyway".
- Update signing (Sparkle family only) is a separate EdDSA key. Keep keys in CI secrets, fall back to unsigned with a loud note for forks, and fail the *release* job early when a key is missing.
- Tell the user to back up every private key in a password manager. Losing the update key strands every installed copy; losing the code-signing cert makes macOS ask for permissions again.
- If there is no notarization / store signing, document the first-launch workaround in the README.

## Step 8 — Install, reinstall, uninstall

- Store an install marker (e.g. the app bundle's inode, or a random ID written next to the binary). A changed marker without `updateInstalling` = fresh reinstall → show onboarding again.
- Offer **Uninstall…** (desktop): trash the app, reset its permissions and login item, optionally delete data (checkbox, on by default).

## Step 9 — The About page

Build it from `references/about-page.md` (full checklist with reasons). In short, top to bottom:
1. App icon, app name from `BuildInfo` (so the test copy says "App Test"), channel tag pill for non-stable builds.
2. **"Version <fullVersion>"**, selectable for copy-paste.
3. One-line description + "Made by <author>" linked.
4. Support links: Website/GitHub · Report a Bug · Ideas & Questions · Send Feedback (mailto with the version in the subject) · Security Issue.
5. Legal links: Privacy · License · Acknowledgements (third-party notices bundled in the app).
6. Quit button (tray/menu-bar apps).
7. Footer: "© <year> <author> · <license> · Provided as is, without warranty of any kind."
8. Hidden tools: Show/Reset onboarding, Uninstall. Always visible in local/test builds; in beta/stable revealed by clicking the version a few times (random 5–9 per visit).

## Step 10 — Document and dry-run

- Add a "Branches and release channels" section to CONTRIBUTING (diagram, table, how to promote, hotfix flow, one-time setup, key backup). Keep it in sync with what the scripts actually do.
- Bug report template asks for the `fullVersion` string and says where to find it.
- Dry run with the user: merge a PR into `test` → check the test artifact's badge and build number → promote to `beta` → check the pre-release, the feed item, the version → install, join beta, Check for Updates → promote to `main` → approve → check the stable release.

## Gotchas

- Promotions must be merge commits. A squash into `beta` breaks shared history and the next promotion conflicts.
- `test` must be linear (squash/rebase) or the build number counts merge internals.
- Release jobs need full git history for both tags and build numbers.
- Don't let the release workflow cancel itself mid-publish (concurrency, `cancel-in-progress: false`).
- Org-level settings can block Actions from opening PRs; the setup script prints the fix.
- If the docs and the scripts disagree about tag format, the scripts win; fix the docs.
