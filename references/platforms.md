# Platform mapping

How the four ideas (branches = channels, separate identity per channel, `.0` = stable, one filtered feed) land on each platform. Read only your section.

Contents: macOS outside the App Store · Windows desktop · Electron · iOS / iPadOS / Apple App Store · Android · Web apps · CLI tools and libraries · Browser extensions

---

## macOS outside the App Store (Sparkle 2)

The original implementation (Slashlight: SwiftPM, menu bar app).

- **Identity:** the build script writes Info.plist per `CHANNEL`: `CFBundleIdentifier` (`<id>.dev` / `<id>.test` / `<id>`), `CFBundleName`, `CFBundleDisplayName` and **`CFBundleExecutable`** (so Activity Monitor and `ps` show "App Test"). Name the `.dmg` and the copy in `/Applications` the same. Custom keys: `<App>Channel`, `<App>Commit`, `<App>PullRequest`. `CFBundleShortVersionString` = version without `-dev`; `CFBundleVersion` = build number.
- **Visible marker:** preview builds use `NSApp.setActivationPolicy(.regular)` and `NSApp.dockTile.badgeLabel = BuildInfo.badge`; beta/stable stay `LSUIElement` (menu bar only) or normal, as the app is.
- **Updater:** Sparkle 2 via SPM; embed `Sparkle.framework` in `Contents/Frameworks` and `install_name_tool -add_rpath @executable_path/../Frameworks`. Info.plist: `SUFeedURL`, `SUPublicEDKey`, `SUEnableAutomaticChecks`. Start `SPUStandardUpdaterController` only when running from a `.app` and the key is non-empty (local/test builds ship no key → never check).
  - Beta: implement `SPUUpdaterDelegate.allowedChannels(for:)` → `["beta"]` when the setting is on, else `[]`. On toggle call `updater.resetUpdateCycleAfterShortDelay()`.
  - `automaticallyDownloadsUpdates` ← "Automatically install updates".
  - `updater(_:willInstallUpdate:)` → persist `updateInstalling = true`.
  - Menu bar apps: `supportsGentleScheduledUpdateReminders = true`, and activate the app before showing the update window.
- **Feed:** appcast on a `gh-pages` branch served by GitHub Pages. In CI: `sign_update --ed-key-file key dmg` (from `.build/artifacts/sparkle/Sparkle/bin/`), then `scripts/appcast-add.py` with `--channel beta` for betas, then PUT the file back via the GitHub contents API. Keys: `generate_keys --account <app>` once; `-x file` exports the private key → secret `SPARKLE_PRIVATE_KEY`; public key → variable `SPARKLE_PUBLIC_KEY`.
- **Code signing:** without a Developer ID, make one self-signed code-signing cert (`openssl` → `.p12` → `security import`), store as `SIGNING_P12` + `SIGNING_P12_PASSWORD`, import in CI into a temp keychain, `codesign --force --deep --sign "<Name>"`. A separate self-signed "App Dev" cert on the dev machine keeps local grants. TCC (Accessibility, Screen Recording) keys grants to identity + bundle ID, so this is what makes permissions survive updates. Without notarization, the README documents `xattr -dr com.apple.quarantine /Applications/App.app` or right-click → Open.
- **Universal binary:** SwiftPM `--arch arm64 --arch x86_64` goes through Xcode's build system and can fail on build plugins; building each `--triple <arch>-apple-macosx<min>` and `lipo -create` always works.
- **DMG:** drag-to-Applications image with a background picture; `shasum -a 256` into `SHA256SUMS.txt`.
- **Install marker:** `"\(systemNumber):\(systemFileNumber)"` of the bundle from `FileManager.attributesOfItem`.

## Windows desktop (non-Electron)

- **Identity:** different `AppUserModelID`, product name, install dir and `%APPDATA%` folder per channel. Taskbar overlay icon (`ITaskbarList3::SetOverlayIcon`) or title suffix " — Test" as the marker.
- **Updater:** WinSparkle (Sparkle-style appcast with EdDSA; check whether your version filters `sparkle:channel`, otherwise publish `appcast.xml` and `appcast-beta.xml` and switch with `win_sparkle_set_appcast_url` before init), Velopack (channels built in: `--channel beta`), or MSIX App Installer (`.appinstaller` file per channel).
- **Signing:** Authenticode cert (or Azure Trusted Signing). Without one, SmartScreen warns; document it.
- Version: Windows file versions are 4 numbers; use `X.Y.Z.<build>`.

## Electron

- **Identity:** `appId`, `productName` and the `userData` folder per channel. Generate the electron-builder config from `CHANNEL` (a JS config file reading `process.env.CHANNEL`, or `extraMetadata`), and call `app.setName()` / `app.setPath('userData', …)` early in main so data folders never mix. Marker: `app.dock.setBadge(BuildInfo.badge)` on macOS, `win.setOverlayIcon()` on Windows, window-title suffix everywhere.
- **BuildInfo:** the build writes `build-info.json` (channel, version, build, commit, PR) into the app resources; main reads it (missing file = local) and exposes it to React through the preload (`contextBridge.exposeInMainWorld('buildInfo', …)`).
- **Version:** the release job writes the tag into `package.json` before building (`npm version "${TAG#v}" --no-git-tag-version`); `VERSION` stays the source of truth.
- **Updater:** electron-updater with the GitHub provider; the releases themselves are the feed. Upload every `latest*.yml` (`latest.yml`, `latest-mac.yml`, `latest-linux.yml`) and blockmap with the installers. Updates are checked by the sha512 in those files, so there is no separate update key and no `gh-pages` feed.
  - Beta: `autoUpdater.allowPrerelease = settings.betaUpdates`; keep `allowDowngrade = false`. Don't use `autoUpdater.channel = "beta"`: it expects `-beta` version suffixes (which this scheme doesn't produce) and turns `allowDowngrade` on. Dry-run once that a beta user is offered a plain-numbered GitHub pre-release.
  - `autoUpdater.autoDownload` / `autoInstallOnAppQuit` ← "Automatically install updates". On toggle, call `checkForUpdates()` again.
  - Start the updater only when `app.isPackaged` and the channel is beta or stable.
  - Persist `updateInstalling = true` in the `update-downloaded` handler / before `quitAndInstall()`.
- **Targets:** macOS auto-update (Squirrel.Mac) needs a **signed** app and the `zip` target next to the `dmg`. Windows: `nsis`. Linux: `AppImage` updates itself; `deb`/`rpm` don't.
- **Signing:** macOS: set `mac.identity` to the certificate's name and `mac.notarize: false` when there's no Developer ID; electron-builder reads the identity from `CSC_LINK` (base64 .p12) + `CSC_KEY_PASSWORD`, so map the `SIGNING_P12` secrets to those instead of running `import-signing-identity.sh`. Keep the same identity forever: Squirrel.Mac checks that the update is signed by the same identity as the running app (verify this once with a self-signed cert in the dry run). Windows: real Authenticode cert or unsigned; without one, leave `publisherName` unset so the updater doesn't verify a publisher.
- **Builds:** one release job per OS (matrix `macos-latest`, `windows-latest`, `ubuntu-latest`) each running `electron-builder --publish never`, then one final job that downloads all artifacts and runs `gh release create` once. (Or `--publish always` with `GH_TOKEN` on each runner after the plan job created a draft release.)
- **Install marker:** a random ID in a file next to the executable (or the exe's path + ctime) versus the copy in `userData`.
- **Smoke test:** the packaged app doesn't answer `--version` by default; check that the artifact exists, `codesign --verify` passes on mac, and `latest*.yml` lists the right version.

## iOS / iPadOS / Apple App Store

The store is the updater; you only map channels.
- **test** → TestFlight *internal* group (or ad-hoc/dev builds). **beta** → TestFlight *external* group. **stable** → App Store release (phased release on).
- One bundle ID for beta+stable (TestFlight requires it). A separate `<id>.dev` scheme/config for local builds with a different display name and icon ribbon (`DEV`).
- `CFBundleVersion` must strictly increase across all uploads: the test-branch build number works; add `BUILD_OFFSET` if earlier uploads used higher numbers.
- Marketing version: App Store versions can't contain letters, and every train needs a new version, so the `X.Y.Z` scheme fits as is (stable `X.Y.0`, betas `X.Y.Z` uploaded to TestFlight under the *next* version train).
- No in-app beta toggle (Apple forbids promoting betas in-app); the About page shows "Join the beta" as a public TestFlight link instead.
- CI: Fastlane (`pilot`, `deliver`) or `xcodebuild` + `xcrun altool`/App Store Connect API key as secrets. The `stable` environment approval gates "submit for review".

## Android

- **Channels:** Play tracks: test → internal testing, beta → open/closed testing, stable → production (staged rollout).
- Local/test builds: `applicationIdSuffix ".dev"` / `".test"` and a `resValue` app name per build type/flavor, so they install side by side.
- `versionCode` = build number (+ offset); `versionName` = tag without `v`.
- In-app beta toggle: not possible directly; About shows a link to the Play testing opt-in page (`https://play.google.com/apps/testing/<package>`). Outside Play (F-Droid/APK), use an update JSON feed with a `channel` field.
- CI: Gradle Play Publisher or Fastlane `supply`, service-account JSON as secret; upload key + Play App Signing.

## Web apps

- **Channels = deploy targets:** `test` → preview/staging URL, `beta` → `beta.example.com` (or same domain with a beta cookie), `main` → production. Promotions and release tags work exactly the same; "publish" = deploy.
- **Identity:** a banner/ribbon "TEST · build 214" or "BETA" on non-stable deploys; separate storage namespaces/cookies so test data never touches prod.
- **Beta toggle:** Settings → "Join the beta program" sets a cookie/flag that routes to the beta deployment (edge rewrite) or enables beta feature flags server-side. Leaving it just clears the cookie (web has no downgrade problem, but warn if beta-only data migrations exist: run migrations backwards-compatibly).
- **Updates:** "A new version is available — Reload" toast when the deployed version (poll `/version.json` or service-worker update) differs from the loaded one.
- Version and build go into the bundle at build time (`import.meta.env`, a generated `build-info.json`).

## CLI tools and libraries

- **Channels = registry tags:** npm `dist-tag` (`next` for beta, `latest` for stable), PyPI pre-releases (`X.Y.Zb1`, so keep SemVer pre-release syntax here, see Step 3), Homebrew a separate `app@beta` formula or a tap branch, crates.io pre-release versions.
- Libraries should use strict SemVer (`X.Y.Z-beta.N`), since dependents' resolvers rely on it; the `.0` scheme is for apps.
- `--version` prints `fullVersion`; `app version --verbose` prints channel, commit, build date.
- Self-updating CLIs: `app self-update [--beta]` reading the GitHub releases API (`prerelease` flag = beta).
- "About" equivalent: `--version` plus `app about` / `--help` footer with repo, issues, license, notices (`app licenses`).

## Browser extensions

- Chrome Web Store / AMO: publish beta as a separate unlisted listing ("App Beta") with its own ID; stable is the main listing. Store auto-updates both.
- `manifest.version` must be 1–4 dot-separated integers: `X.Y.Z` works; put the build number in `version_name` ("0.4.6 (build 214) beta").
