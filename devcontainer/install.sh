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
    command -v "$cli" >/dev/null 2>&1 && continue
    read -r url interpreter <<<"$(installer_for "$cli")"
    # Downloaded before piping so a failed download is not masked by the interpreter's exit status.
    if script="$(curl -fsSL "$url")"; then
      printf '%s\n' "$script" | "$interpreter" || status=1
    else
      echo "install.sh: download failed: $url" >&2
      status=1
    fi
  done
  return "$status"
}

main() {
  run_step link-configs link_configs
  run_step gitconfig include_gitconfig
  run_step install-clis install_clis
  if [ -n "$FAILED_STEPS" ]; then
    echo "install.sh: failed steps:$FAILED_STEPS" >&2
    return 1
  fi
}

main
