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

cat >"$STUB_DIR/curl" <<'STUBEOF'
#!/usr/bin/env bash
url="${*: -1}"
echo "$url" >>"$STUB_DIR/curl.log"
[ "$url" = "${STUB_CURL_FAIL_URL:-}" ] && exit 22
case "$url" in
  https://claude.ai/install.sh) name=claude ;;
  https://chatgpt.com/codex/install.sh) name=codex ;;
  https://antigravity.google/cli/install.sh) name=agy ;;
  *) exit 22 ;;
esac
upper="$(echo "$name" | tr '[:lower:]' '[:upper:]')"
cat <<INSTALLER
case ":\$PATH:" in *":\$HOME/.local/bin:"*) echo "$name on-path" ;; *) echo "$name off-path" ;; esac >>"\$STUB_DIR/installer-path.log"
echo "$name \${CODEX_NON_INTERACTIVE:-unset}" >>"\$STUB_DIR/installer-env.log"
mkdir -p "\$HOME/.local/bin"
cat >"\$HOME/.local/bin/$name" <<'CLI'
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"\$STUB_DIR/$name.log"
if [ "\$1" = --setting-sources ] && [ "\${CLAUDE_CODE_SYNC_PLUGIN_INSTALL:-}" != 1 ]; then echo sync-env-missing >>"\$STUB_DIR/$name.log"; fi
exit "\${STUB_${upper}_EXIT:-0}"
CLI
chmod +x "\$HOME/.local/bin/$name"
INSTALLER
STUBEOF
chmod +x "$STUB_DIR/curl"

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

assert_eq installs_three_clis 3 "$(wc -l <"$STUB_DIR/curl.log" | tr -d ' ')"
assert_eq installed_claude_on_path "$HOME/.local/bin/claude" "$(PATH="$HOME/.local/bin:$PATH" command -v claude)"
"$REPO/devcontainer/install.sh" >/dev/null 2>&1
assert_eq rerun_skips_installed_clis 3 "$(wc -l <"$STUB_DIR/curl.log" | tr -d ' ')"
rm -rf "$HOME/.local/bin" && : >"$STUB_DIR/curl.log"
STUB_CURL_FAIL_URL=https://chatgpt.com/codex/install.sh "$REPO/devcontainer/install.sh" >"$T/fail.out" 2>&1; assert_eq cli_failure_exit 1 "$?"
assert_eq other_clis_still_installed yes "$([ -x "$HOME/.local/bin/agy" ] && echo yes || echo no)"
assert_eq reports_install_clis_failure 1 "$(grep -c 'install.sh: failed steps: install-clis' "$T/fail.out")"

expected_installs="$(jq -r '.enabledPlugins | to_entries[] | select(.value) | "plugin install \(.key)"' "$REPO/.claude/settings.json" | sort)"
assert_eq syncs_marketplaces_first "--setting-sources user -p /usage" "$(head -1 "$STUB_DIR/claude.log")"
assert_eq sync_sets_env 0 "$(grep -c sync-env-missing "$STUB_DIR/claude.log")"
assert_eq installs_enabled_plugins "$expected_installs" "$(grep '^plugin install ' "$STUB_DIR/claude.log" | sort -u)"
rm -rf "$HOME/.claude"
STUB_CLAUDE_EXIT=1 "$REPO/devcontainer/install.sh" >"$T/plugin-fail.out" 2>&1; assert_eq plugin_failure_exit 1 "$?"
assert_eq links_despite_plugin_failure "$REPO/.claude/settings.json" "$(readlink "$HOME/.claude/settings.json")"
assert_eq reports_claude_plugins_failure 1 "$(grep -c 'install.sh: failed steps: claude-plugins' "$T/plugin-fail.out")"

assert_eq installers_run_without_local_bin_on_path 0 "$(grep -c on-path "$STUB_DIR/installer-path.log")"
assert_eq codex_installer_non_interactive "codex 1" "$(grep '^codex ' "$STUB_DIR/installer-env.log" | sort -u)"

mkdir -p "$T/nogit" && cp -R "$REPO/devcontainer" "$T/nogit/"
"$T/nogit/devcontainer/install.sh" >"$T/nogit.out" 2>&1; assert_eq nogit_exit 1 "$?"
assert_eq reports_link_configs_failure_without_git 1 "$(grep -c 'install.sh: failed steps: link-configs' "$T/nogit.out")"

finish
