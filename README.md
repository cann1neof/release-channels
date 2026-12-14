# release-channels

An agent skill that sets up a complete release system for any app:

- **test → beta → stable** channels as branches, moved forward by promotion PRs
- **Versions** `CORE.STABLE.MINOR` (stable ends in `.0`, betas never do) and **build numbers** that count PRs merged into `test`
- Each channel as its **own app identity** (Dev / Test / real app side by side)
- Automated **releases** from GitHub Actions, with an approval gate for stable
- **In-app updates** with a "Join the beta program" toggle
- **Signing** without a paid developer account
- A complete **About page**

Platform notes cover macOS (Sparkle), Windows, Electron, iOS/TestFlight, Android/Play, web apps, CLI tools/libraries and browser extensions.

## Layout

| Path | What |
|---|---|
| `SKILL.md` | The workflow the agent follows |
| `references/platforms.md` | How each step maps to each platform |
| `references/github-workflows.md` | ci / release / promote / dependabot templates |
| `references/about-page.md` | About page checklist |
| `scripts/` | `next-version.sh`, `build-number.sh`, `setup-release-channels.sh`, `import-signing-identity.sh`, `appcast-add.py`: copied into the target project |

## Install

**Claude Code (all projects):**

```bash
ln -s ~/Documents/repos/release-channels ~/.claude/skills/release-channels
```

**One project only:** link or copy the folder into `<project>/.claude/skills/release-channels`.

**Claude.ai / desktop app:** zip the folder (`zip -r release-channels.zip . -x '.git/*'`) and upload it under Settings → Capabilities → Skills.

Then ask: "set up versions, a beta program and an About page for this app".
