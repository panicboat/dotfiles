#!/usr/bin/env bash
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
GIT_CONFIG_GLOBAL="$(cd "$(dirname "$0")/.." && pwd)/.gitconfig"
export GIT_CONFIG_GLOBAL

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
git init -q -b trunk "$T/seed"
git -C "$T/seed" -c core.hooksPath=/dev/null commit -q --allow-empty -m init
git clone -q --bare "$T/seed" "$T/origin.git"
git clone -q "$T/origin.git" "$T/repo"
git -C "$T/seed" -c core.hooksPath=/dev/null commit -q --allow-empty -m newer
git -C "$T/seed" push -q "$T/origin.git" trunk

mkdir -p "$T/repo/sub"
cd "$T/repo/sub" || exit 1
git wt feat/login >/dev/null 2>&1; assert_eq wt_exit 0 "$?"
assert_eq wt_dir_replaces_slash feat/login "$(git -C "$T/repo/.worktrees/feat-login" branch --show-current)"
assert_eq wt_base_is_fetched_default_branch "$(git -C "$T/seed" rev-parse trunk)" "$(git -C "$T/repo/.worktrees/feat-login" rev-parse HEAD)"
assert_eq wt_excludes_worktrees_once 1 "$(grep -cx '/.worktrees/' "$T/repo/.git/info/exclude")"

cd "$T/repo/.worktrees/feat-login" || exit 1
git wt fix/x >/dev/null 2>&1
assert_eq wt_from_worktree_uses_main_checkout fix/x "$(git -C "$T/repo/.worktrees/fix-x" branch --show-current)"
assert_eq wt_excludes_worktrees_once_after_rerun 1 "$(grep -cx '/.worktrees/' "$T/repo/.git/info/exclude")"

git wt 2>/dev/null; assert_eq wt_without_branch_fails 2 "$?"

assert_eq push_sets_upstream_automatically true "$(git config --get push.autoSetupRemote)"

finish
