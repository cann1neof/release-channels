# GitHub Actions templates

Copy and adapt. The release template is the **Sparkle (self-updating Mac app) variant**; the steps marked `# Sparkle` are dropped or swapped for other platforms (see the end of the release section). Placeholders: `<App>`, `<build command>`, `<package command>`, `<artifact>`. Pin every third-party action by commit SHA with the version in a trailing comment (`uses: actions/checkout@<sha> # v4.2.2`); the tags below are for readability only.

## ci.yml

```yaml
name: CI
on:
  push:
    branches: [test, beta, main]
  pull_request:
  workflow_dispatch:
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
permissions:
  contents: read
jobs:
  build-and-test:
    name: Build & test            # the required status check in the rulesets
    runs-on: <runner>
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0, persist-credentials: false }   # full history: build number
      - name: Test
        run: <test command>
      - name: Build (channel by branch)
        env:
          PR_NUMBER: ${{ github.event.pull_request.number }}
        run: |
          case "$GITHUB_REF_NAME" in beta) CHANNEL=beta ;; main) CHANNEL=stable ;; *) CHANNEL=test ;; esac
          [[ "$GITHUB_EVENT_NAME" == pull_request ]] && CHANNEL=pr
          export CHANNEL BUILD_NUMBER="$(scripts/build-number.sh)"
          <build command>
      - name: Smoke test
        run: <verify the artifact: it exists, its metadata lints (plutil / manifest), its signature verifies, the version inside matches>
      - uses: actions/upload-artifact@v4
        with:
          name: <App>-${{ github.sha }}
          path: <artifact>
          retention-days: 14
```

## release.yml

```yaml
name: Release
on:
  push:
    branches: [main, beta]
    tags: ["v*"]
permissions:
  contents: read
concurrency:
  group: release
  cancel-in-progress: false        # never kill a half-published release
jobs:
  plan:
    runs-on: ubuntu-latest
    outputs:
      tag: ${{ steps.plan.outputs.tag }}
      channel: ${{ steps.plan.outputs.channel }}
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0, persist-credentials: false }
      - id: plan
        run: |
          TAG=""; CHANNEL=stable
          case "$GITHUB_REF" in
            refs/tags/v*) TAG="$GITHUB_REF_NAME"; [[ "$TAG" == *-* || ! "$TAG" =~ \.0$ ]] && CHANNEL=beta ;;
            refs/heads/beta) CHANNEL=beta; TAG="$(scripts/next-version.sh beta)" ;;
            refs/heads/main) TAG="$(scripts/next-version.sh stable)" ;;
          esac
          echo "tag=$TAG" >> "$GITHUB_OUTPUT"; echo "channel=$CHANNEL" >> "$GITHUB_OUTPUT"
          echo "Release: ${TAG:-none} ($CHANNEL)" >> "$GITHUB_STEP_SUMMARY"

  release:
    needs: plan
    if: needs.plan.outputs.tag != ''
    runs-on: <runner>
    environment: ${{ needs.plan.outputs.channel }}   # "stable" has a required reviewer
    permissions:
      contents: write
    env:
      TAG: ${{ needs.plan.outputs.tag }}
      CHANNEL: ${{ needs.plan.outputs.channel }}
      GH_TOKEN: ${{ github.token }}
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0, persist-credentials: false }
      - run: echo "BUILD_NUMBER=$(scripts/build-number.sh)" | tee -a "$GITHUB_ENV"
      - name: Check keys            # Sparkle
        env:
          UPDATE_KEY: ${{ secrets.UPDATE_PRIVATE_KEY }}
        run: '[[ -n "$UPDATE_KEY" ]] || { echo "::error::Set UPDATE_PRIVATE_KEY (see CONTRIBUTING)"; exit 1; }'
      - run: <test command>
      - name: Signing identity
        env: { SIGNING_P12: "${{ secrets.SIGNING_P12 }}", SIGNING_P12_PASSWORD: "${{ secrets.SIGNING_P12_PASSWORD }}" }
        run: scripts/import-signing-identity.sh   # falls back to unsigned with a warning when empty
      - name: Build
        run: |
          VERSION="${TAG#v}" <build command> && <package command>
          (cd dist && shasum -a 256 <artifacts> > SHA256SUMS.txt)
      - name: Sign update           # Sparkle
        id: sign
        env: { UPDATE_KEY: "${{ secrets.UPDATE_PRIVATE_KEY }}" }
        run: <write key to $RUNNER_TEMP with umask 077, sign, delete key, echo "signature=..." >> $GITHUB_OUTPUT>
      - name: Publish release
        run: |
          PRE=(); [[ "$CHANNEL" == beta ]] && PRE=(--prerelease)
          gh release create "$TAG" <artifacts> SHA256SUMS.txt --target "$GITHUB_SHA" \
            --title "<App> $TAG" --generate-notes "${PRE[@]}"
      - name: Update feed           # Sparkle
        env: { SIGNATURE: "${{ steps.sign.outputs.signature }}" }
        run: |
          FEED="$RUNNER_TEMP/appcast.xml"; API="repos/$GITHUB_REPOSITORY/contents/appcast.xml"
          SHA="$(gh api "$API?ref=gh-pages" --jq .sha 2>/dev/null || true)"
          [[ -n "$SHA" ]] && gh api "$API?ref=gh-pages" -H "Accept: application/vnd.github.raw" > "$FEED"
          URL="https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG/<artifact name>"
          CH=(); [[ "$CHANNEL" == beta ]] && CH=(--channel beta)
          python3 scripts/appcast-add.py "$FEED" "<App>" "$TAG" "$BUILD_NUMBER" "$URL" "$SIGNATURE" "${CH[@]}"
          ARGS=(-f branch=gh-pages -f "message=Feed: $TAG" -f "content=$(base64 < "$FEED" | tr -d '\n')")
          [[ -n "$SHA" ]] && ARGS+=(-f "sha=$SHA")
          gh api -X PUT "$API" "${ARGS[@]}" --jq .commit.html_url
```

Other platforms keep the plan job, the environment gate and the concurrency, and change the release job:
- **Electron:** drop the three `# Sparkle` steps. Build in a matrix (one job per OS, `electron-builder --publish never`, upload artifacts), then one `publish` job (`needs: build`) that downloads them and runs `gh release create` with installers, blockmaps, every `latest*.yml` and `SHA256SUMS.txt`. Signing via `CSC_LINK`/`CSC_KEY_PASSWORD`.
- **Store apps:** replace "Sign update / Publish / Update feed" with the upload to the channel's track (TestFlight group, Play track); a GitHub release is optional.
- **Registries:** publish with the channel's dist-tag (`npm publish --tag next` for beta).
- **Web apps:** replace them with a deploy to the channel's target.

## promote.yml

```yaml
name: Promote
on:
  workflow_dispatch:
    inputs:
      promotion:
        type: choice
        options: ["test → beta", "beta → main", "main → beta (back-merge)", "beta → test (back-merge)"]
permissions:
  contents: read
  pull-requests: write
jobs:
  promote:
    runs-on: ubuntu-latest
    env: { GH_TOKEN: "${{ github.token }}", PROMOTION: "${{ inputs.promotion }}" }
    steps:
      - run: |
          case "$PROMOTION" in
            "test → beta") HEAD=test BASE=beta ;;
            "beta → main") HEAD=beta BASE=main ;;
            "main → beta (back-merge)") HEAD=main BASE=beta ;;
            "beta → test (back-merge)") HEAD=beta BASE=test ;;
          esac
          R="$GITHUB_REPOSITORY"
          [[ "$(gh api "repos/$R/compare/$BASE...$HEAD" --jq .ahead_by)" == 0 ]] && { echo "$BASE already has $HEAD"; exit 0; }
          OPEN="$(gh pr list -R "$R" --base "$BASE" --head "$HEAD" --state open --json url --jq '.[0].url // empty')"
          [[ -n "$OPEN" ]] && { echo "Already open: $OPEN"; exit 0; }
          COMMITS="$(gh api "repos/$R/compare/$BASE...$HEAD" \
            --jq '.commits[] | select(.parents | length == 1) | "- \(.commit.message | split("\n")[0]) (\(.sha[0:7]))"')"
          BODY="$(printf 'Promotes `%s` to `%s`.\n\n%s\n\nMerge with **Create a merge commit**.' "$HEAD" "$BASE" "$COMMITS")"
          gh pr create -R "$R" --base "$BASE" --head "$HEAD" --title "Promote $HEAD → $BASE" --body "$BODY"
```

Run from a terminal: `gh workflow run promote.yml -f promotion="test → beta"`.

## dependabot.yml

```yaml
version: 2
updates:
  - package-ecosystem: <ecosystem>
    directory: /
    target-branch: test
    schedule: { interval: weekly }
    cooldown: { default-days: 7 }
  - package-ecosystem: github-actions
    directory: /
    target-branch: test
    schedule: { interval: weekly }
    cooldown: { default-days: 7 }
```
