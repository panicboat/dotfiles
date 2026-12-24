#!/usr/bin/env bash
set -u

DOTFILES_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL_BIN="$HOME/.local/bin"
FAILED_STEPS=""

run_step() {
  local name="$1" fn="$2"
  echo "install.sh: $name"
  "$fn" || FAILED_STEPS="$FAILED_STEPS $name"
}

link_configs() {
  local paths path status=0
  paths="$(git -C "$DOTFILES_DIR" ls-files -- .claude .codex .gemini .githooks AGENTS.md)" || return 1
  [ -n "$paths" ] || return 1
  while IFS= read -r path; do
    mkdir -p "$HOME/$(dirname "$path")" && ln -sfn "$DOTFILES_DIR/$path" "$HOME/$path" || status=1
  done <<<"$paths"
  return "$status"
}

# Included rather than linked so the ~/.gitconfig that VS Code copies in (credential helper) stays.
include_gitconfig() {
  local target="$DOTFILES_DIR/.gitconfig"
  git config --global --get-all include.path | grep -qxF "$target" && return 0
  git config --global --add include.path "$target"
}

installer_for() {
  case "$1" in
    claude) echo "https://claude.ai/install.sh bash" ;;
    codex) echo "https://chatgpt.com/codex/install.sh sh" ;;
    agy) echo "https://antigravity.google/cli/install.sh bash" ;;
  esac
}

install_clis() {
  local cli url interpreter script status=0
  for cli in claude codex agy; do
    { command -v "$cli" || [ -x "$LOCAL_BIN/$cli" ]; } >/dev/null 2>&1 && continue
    read -r url interpreter <<<"$(installer_for "$cli")"
    # Downloaded before piping so a failed download is not masked by the interpreter's exit status.
    if script="$(curl -fsSL "$url")"; then
      printf '%s\n' "$script" | CODEX_NON_INTERACTIVE=1 "$interpreter" || status=1
    else
      echo "install.sh: download failed: $url" >&2
      status=1
    fi
  done
  return "$status"
}

enabled_plugins() {
  python3 -c 'import json, sys
for plugin_id, enabled in json.load(open(sys.argv[1])).get("enabledPlugins", {}).items():
    if enabled is True:
        print(plugin_id)' "$DOTFILES_DIR/.claude/settings.json"
}

install_claude_plugins() {
  local plugins plugin_id status=0
  # `claude plugin install` cannot resolve extraKnownMarketplaces until a session start registers them.
  CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1 claude --setting-sources user -p /usage >/dev/null || status=1
  plugins="$(enabled_plugins)" || return 1
  for plugin_id in $plugins; do
    claude plugin install "$plugin_id" || status=1
  done
  return "$status"
}

warn_missing_prerequisites() {
  command -v python3 >/dev/null 2>&1 || echo "install.sh: python3 not found; hooks in .githooks will not run" >&2
  return 0
}

main() {
  run_step link-configs link_configs
  run_step gitconfig include_gitconfig
  run_step install-clis install_clis
  # Added only after the installers ran: they skip writing PATH to shell profiles when it is already set.
  PATH="$LOCAL_BIN:$PATH"
  run_step claude-plugins install_claude_plugins
  warn_missing_prerequisites
  if [ -n "$FAILED_STEPS" ]; then
    echo "install.sh: failed steps:$FAILED_STEPS" >&2
    return 1
  fi
}

main
