#!/usr/bin/env bash
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
HOME="$T/home"
STUB_DIR="$T/stub"
export HOME STUB_DIR
unset GIT_CONFIG_GLOBAL
mkdir -p "$HOME" "$STUB_DIR"
PATH="$STUB_DIR:/usr/bin:/bin"

mkdir -p "$HOME/.claude" && echo stale >"$HOME/.claude/settings.json"
"$REPO/devcontainer/install.sh" >"$T/run1.out" 2>&1; assert_eq first_run_exit 0 "$?"
assert_eq links_claude_settings "$REPO/.claude/settings.json" "$(readlink "$HOME/.claude/settings.json")"
assert_eq links_codex_config "$REPO/.codex/config.toml" "$(readlink "$HOME/.codex/config.toml")"
assert_eq links_gemini_plugin "$REPO/.gemini/config/plugins/gh-guard/hooks.json" "$(readlink "$HOME/.gemini/config/plugins/gh-guard/hooks.json")"
assert_eq links_githooks "$REPO/.githooks/commit-msg" "$(readlink "$HOME/.githooks/commit-msg")"
assert_eq links_agents_md "$REPO/AGENTS.md" "$(readlink "$HOME/AGENTS.md")"
assert_eq skips_zshrc no "$([ -e "$HOME/.zshrc" ] && echo yes || echo no)"
assert_eq skips_gitconfig_link no "$([ -L "$HOME/.gitconfig" ] && echo yes || echo no)"
# SC2088: the tilde is the literal value stored in .gitconfig.
# shellcheck disable=SC2088
assert_eq gitconfig_hooks_path "~/.githooks" "$(git -C "$HOME" config --get core.hooksPath)"
"$REPO/devcontainer/install.sh" >"$T/run2.out" 2>&1; assert_eq second_run_exit 0 "$?"
assert_eq include_added_once 1 "$(git config --global --get-all include.path | grep -c "$REPO/.gitconfig")"

finish
