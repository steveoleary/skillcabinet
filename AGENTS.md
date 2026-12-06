# SkillCabinet – notes for agents

A SwiftUI Mac app over the `skills` CLI (vercel-labs/skills). Read README.md first.

- **The CLI does every change.** Never write to `~/.agents`, `~/.claude/skills` or a lock file
  from the app; build the arguments in `SkillsCommand` and run them. Every mutating command
  gets `-y` and stdin is closed, so a prompt fails instead of hanging.
- **Text output is a contract we don't own.** Only `list` and `add` have `--json`; `check` and
  `add --list` are parsed from text. When a CLI release changes them, capture fresh output into
  `Tests/SkillCabinetTests/Fixtures` (run with `NO_COLOR=1`) and fix the parser against it.
- **Global commands run from a neutral folder** (`SkillsCLI.neutralDirectory`): the CLI
  treats a `skills-lock.json` in the working directory as a project, and a home folder can
  have one.
- **Agent markers are stripped** from the child environment (`CLAUDECODE`, `AI_AGENT`, …) so the
  CLI behaves the same whether the app was launched from Finder or from an agent's shell.
- **Never `add` from inside a skills store** (`~/.agents/skills/<name>` and friends): it has
  emptied the source folder before. `AppModel.isInsideSkillsStore` refuses it.
- **Table cells and context menus don't reliably get `@Environment(AppModel.self)`**: the source
  page crashed on it. Views used inside a `Table` row or a `contextMenu` take the model as a `let`.
- Build with `./install.sh` (xcodegen + xcodebuild, ad-hoc signed, installed to
  `~/Applications`). The `.xcodeproj` is generated and ignored. Tests: `./install.sh test`.
  Piped from GitHub, the same script clones to `~/.local/src/skillcabinet` first, so keep it
  runnable on its own: no sourcing other repo files before the bootstrap block.
- Screenshots for checking UI: launch with `-openSection <updates|discover|agents|source:o/r>`,
  then `screencapture -l <window id>`.
