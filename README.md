# SkillCabinet

A Mac app for managing agent skills: a friendly face on
[`npx skills`](https://github.com/vercel-labs/skills), the CLI that installs `SKILL.md` skills into
Claude Code, Codex and the rest.

Everything goes through the CLI. SkillCabinet runs `npx skills …` for you, reads what it prints,
and shows every command and its output in the Activity window (⇧⌘L), so the CLI's lock file
(`~/.agents/.skill-lock.json`, or a project's `skills-lock.json`) stays the one record of what is
installed.

## What it does

- **Installed** – every skill with its description, source, how many agents it's linked into and
  when it last changed. Select one for its SKILL.md, folder, commit and agents; update, remove,
  open or reveal it.
- **Updates** – runs `skills check` (on launch and on ⌘U) and badges what changed upstream.
  Also lists skills in your sources you haven't installed yet.
- **Sources** – one page per repo you install from, built from `skills add <repo> --list`: what
  it offers, what you have, install or remove with a click or a multi-select.
- **Discover** – searches skills.sh (the same search as `skills find`), one-click install.
- **Agents** – which agents the CLI will link into on this Mac and how many skills each has.
  Star the ones new installs go to (default `claude-code codex`).
- **Projects** – the scope menu switches from global skills to a project folder (`skills-lock.json`),
  with restore when a project has a lock but nothing installed.

Settings: where `npx` is (found automatically, nvm included), which CLI version to run, default
agents, copy instead of symlink, telemetry, and shell commands to run before and after installs
and updates. Those default to agent-loadout's `skill-preferences capture`/`restore` when
`~/Projects/agent-loadout` exists, the same pair topgrade runs, because an update overwrites each
skill's `agents/openai.yaml`.

## Install

Needs Xcode and Node 22.20+ (for the CLI itself). XcodeGen is installed with Homebrew if it's
missing.

```bash
curl -fsSL https://raw.githubusercontent.com/steveoleary/skillcabinet/main/install.sh | bash
```

That clones the repo to `~/.local/src/skillcabinet` (or pulls it if it's there; set
`SKILLCABINET_DIR` to put it elsewhere), builds it, and installs `SkillCabinet.app` to
`~/Applications`. Run it again to update.

From a checkout:

```bash
./install.sh          # build, install to ~/Applications and launch
./install.sh update   # git pull, then install
./install.sh test     # unit tests (parsers, commands, the process runner)
./install.sh build    # Release build only
INSTALL_DIR=/Applications ./install.sh   # install for every user instead
```

`open -a SkillCabinet --args -openSection discover -openSearch swiftui` opens straight onto a
screen (`updates`, `agents`, `source:owner/repo`; `-openSkill <name>` selects an installed skill).

## Layout

- `Sources/SkillCabinetKit` – no UI: finds `npx`, builds each command's arguments, runs it, and
  parses `list --json`, `check`, `add --list`, the lock files, SKILL.md frontmatter and the
  skills.sh search. Unit-tested against real CLI output in `Tests/SkillCabinetTests/Fixtures`.
- `Sources/SkillCabinet` – the SwiftUI app.
- `scripts/gen-agents.py` – regenerates the agent list from the CLI's `docs/agents.md` when it
  adds agents. `scripts/make-icon.swift` draws the app icon.
