# The About page

Settings → About is where users find out *what they're running* and *where to go* when something's wrong. Bug reports, support emails and legal obligations all route through it, so every item below has a job. Adapt the wording and layout to the platform's conventions (centered column on macOS/desktop, a list on iOS/Android, a modal or footer page on the web, `--version`/`about` on a CLI).

## Checklist, top to bottom

| # | Item | Why |
|---|---|---|
| 1 | App icon (~72 pt) | Recognition; confirms which app this is |
| 2 | App name from `BuildInfo.name` | The test copy then says "App Test", not "App" |
| 3 | Channel tag pill for non-stable builds: "Beta · build 214", "Test · build 214", "PR #12 · on test 210", "Local build · a1b2c3d" | Testers and you can tell builds apart at a glance |
| 4 | **"Version \<fullVersion\>"**, text-selectable: `0.4.6 (build 214)` + `· beta`/`· test` + commit for preview builds | The exact string bug reports and support need; selectable so users can paste it |
| 5 | One-line description + "Made by \<Author\>" linked to the author's site/GitHub | Creator credit; what the app is |
| 6 | Support links: **Website/GitHub** · **Report a Bug** (`/issues/new/choose`) · **Ideas & Questions** (`/discussions`) · **Send Feedback** (`mailto:` with subject "\<App\> feedback (\<fullVersion\>)", address in the tooltip) · **Security Issue** (`/security/advisories/new` or security email) | Sends each kind of message to the right place, with the version pre-filled |
| 7 | Legal links: **Privacy** · **License** · **Acknowledgements** | Privacy policy is required by stores and expected by users; open-source licenses (MIT, BSD, Apache) require their notices in every copy |
| 8 | Quit \<App\> button (menu-bar / tray apps) | These apps have no Dock/taskbar icon to quit from |
| 9 | Footer: "© \<year\> \<Author\> · \<License\> · Provided as is, without warranty of any kind." | Copyright and the license's no-warranty clause, visible |
| 10 | Hidden tools (see below) | Support and testing helpers without cluttering the page for everyone |

Closed-source/commercial apps: swap "License" for "Terms of Use", drop GitHub links if the repo is private, keep everything else.

## Acknowledgements

- Generate a `ThirdPartyNotices.txt` from the licenses of everything that ships inside the app (linked libraries, bundled frameworks, fonts, icons, data/API attributions such as an exchange-rate API's required credit). Keep a script (`scripts/update-notices.sh` or the ecosystem's license tool: `license-checker`, `cargo about`, `pip-licenses`, `LicensePlist` for iOS, `oss-licenses-plugin` for Android) and rerun it when dependencies change.
- Bundle the file *inside the app* and show it in a scrollable, monospaced, selectable sheet with a Done button. Don't link to a web page only: the notice must travel with every copy.
- Also ship the app's own LICENSE file inside the bundle.

## Hidden tools

- **Show Welcome Tour**, **Reset Welcome Tour** (shows it now and on every launch until finished), **Uninstall \<App\>…** (destructive; confirm dialog with an "Also delete settings and data" checkbox, on by default).
- Local/test builds: always visible.
- Beta/stable: hidden; tapping the version line N times reveals them with a small animation, where N is random 5–9 and re-rolled each time the page opens (so it's discoverable for support — "tap the version a few times" — but not by accident).

## Elsewhere, not on About

- Version + "Check for Updates…" + "Join the beta program" live in Settings → General → **Updates**.
- The app/tray menu shows "Version \<fullVersion\>" as a disabled item and "Check for Updates…".
- Store apps (iOS/Android): instead of a beta toggle, a "Join the beta" link (public TestFlight link / Play testing opt-in URL), plus "Rate on the App Store" if wanted.
- The bug report template asks for the version: "Settings → About, or the release you downloaded."
- Platform metadata mirrors the footer: `NSHumanReadableCopyright` (macOS), `LegalCopyright` (Windows), `copyright` in electron-builder.

## Central link constants

Keep all URLs in one `ProjectLinks` type (repo, author, issues, discussions, security, privacy, license, feedback email) so the About page, menus and onboarding never drift apart.
