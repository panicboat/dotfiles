#!/usr/bin/env bash
set -u

DOTFILES_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATH="$HOME/.local/bin:$PATH"
export PATH
FAILED_STEPS=""

run_step() {
  local name="$1" fn="$2"
  echo "install.sh: $name"
  "$fn" || FAILED_STEPS="$FAILED_STEPS $name"
}

link_configs() {
  local path status=0
  while IFS= read -r path; do
    mkdir -p "$HOME/$(dirname "$path")" && ln -sfn "$DOTFILES_DIR/$path" "$HOME/$path" || status=1
  done < <(git -C "$DOTFILES_DIR" ls-files -- .claude .codex .gemini .githooks AGENTS.md)
  return "$status"
}

# Included rather than linked so the ~/.gitconfig that VS Code copies in (credential helper) stays.
include_gitconfig() {
  local target="$DOTFILES_DIR/.gitconfig"
  git config --global --get-all include.path | grep -qxF "$target" && return 0
  git config --global --add include.path "$target"
}

main() {
  run_step link-configs link_configs
  run_step gitconfig include_gitconfig
  if [ -n "$FAILED_STEPS" ]; then
    echo "install.sh: failed steps:$FAILED_STEPS" >&2
    return 1
  fi
}

main
