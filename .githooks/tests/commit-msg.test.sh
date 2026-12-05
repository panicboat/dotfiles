#!/usr/bin/env bash
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
HOOKS="$(cd "$(dirname "$0")/.." && pwd)"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
git init -q -b main "$T/repo"
cd "$T/repo" || exit 1
git config user.name tester
git config user.email tester@example.com
git config core.hooksPath "$HOOKS"

commit() {
  echo "$RANDOM" >>"${FILE:-f}"
  git add "${FILE:-f}"
  git commit -q "$@" 2>"$T/stderr"
}

commit -s -m "feat: add f"; assert_eq signed_english_passes 0 "$?"
commit -m "feat: add f"; assert_eq unsigned_is_rejected 1 "$?"
grep -q 'Signed-off-by' "$T/stderr"; assert_eq unsigned_error_names_trailer 0 "$?"
commit -s -m "feat: f を追加"; assert_eq japanese_subject_is_rejected 1 "$?"
commit -s -m "feat: add f" -m "本文"; assert_eq japanese_body_is_rejected 1 "$?"
commit -s -m "fix: handle café names"; assert_eq latin_accents_pass 0 "$?"
commit -s -m "feat: add f" -m "Co-Authored-By: X <x@example.com>"; assert_eq co_authored_by_is_rejected 1 "$?"

git reset -q --hard
git checkout -q -b side
FILE=g commit -s -m "feat: side"
git checkout -q main
commit -s -m "feat: main"
git merge -q --no-edit side 2>"$T/stderr"; assert_eq merge_commit_without_signoff_passes 0 "$?"

printf '#!/usr/bin/env bash\necho native-ran >"%s/native"\n' "$T" >.git/hooks/commit-msg
chmod +x .git/hooks/commit-msg
commit -s -m "feat: chained"
assert_eq native_hook_is_chained native-ran "$(cat "$T/native" 2>/dev/null)"

[ "$(readlink "$HOOKS/pre-commit")" = commit-msg ]; assert_eq pre_commit_shares_dispatcher 0 "$?"

finish
