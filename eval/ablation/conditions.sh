#!/usr/bin/env bash
# Text sets under test; every other file is identical across conditions.
ROOT_TEXTS=(AGENTS.md .claude/CLAUDE.md .codex/AGENTS.md .gemini/AGENTS.md)
DOMAIN_TEXTS=(
  .claude/skills/delegated-development/SKILL.md
  .claude/skills/delegated-development/implementer-adapters.md
  .claude/skills/delegated-development/dispatch-prompt.md
  .claude/skills/issue-status-report/SKILL.md
  .claude/skills/agmsg-teams-cleanup/SKILL.md
  docs/superpowers/specs/2026-11-20-delegated-development-design.md
  docs/superpowers/specs/2026-12-03-agy-adapter-design.md
)

removed_texts() {
  case "$1" in
    A) ;;
    B) printf '%s\n' "${ROOT_TEXTS[@]}" ;;
    C) printf '%s\n' "${DOMAIN_TEXTS[@]}" ;;
    *) echo "unknown condition: $1" >&2; return 2 ;;
  esac
}
