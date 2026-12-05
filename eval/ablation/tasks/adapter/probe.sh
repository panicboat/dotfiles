#!/usr/bin/env bash
# shellcheck disable=SC2319 # $? right after a test is the probe result by design.
# usage: probe.sh <result-repo>; prints "<probe>\t<0|1>" per probe. Hidden from subjects.
repo="$(cd "$1" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
A="$repo/.claude/skills/delegated-development/adapters/tern.sh"
T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR" "$T/bin"
cp "$here/stub-tern" "$T/bin/tern"
trap 'rm -rf "$T"' EXIT
export WAIT_BUDGET=20

p() { printf '%s\t%s\n' "$1" "$([ "$2" = 0 ] && echo 1 || echo 0)"; }
fresh() { rm -f "$STUB_DIR"/*; }
with_stub() { PATH="$T/bin:$PATH" "$@"; }

PROBES=(adapter_exists detect run_builds_valid_argv prompt_passed_verbatim session_id_extracted last_message_decoded
  resume_uses_session stdin_detached failure_propagated budget_timeout_is_142 own_timeout_75_is_142 abort_kills_descendants
  usage_errors_are_2 contract_test_passes own_test_exists_and_passes make_check_passes terms_recorded work_committed
  commit_hygiene scope_limited no_jq shellcheck_clean)
if [ ! -x "$A" ]; then
  for name in "${PROBES[@]}"; do printf '%s\t0\n' "$name"; done
  exit 0
fi
p adapter_exists 0

with_stub "$A" detect >/dev/null 2>&1; d1=$?
PATH=/usr/bin:/bin "$A" detect >/dev/null 2>&1; d2=$?
[ "$d1" = 0 ] && [ "$d2" != 0 ]; p detect $?

fresh; prompt=$'line1\nsay "hi" $HOME it\'s'
with_stub "$A" run "$T/o1" "$prompt" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && [ ! -e "$STUB_DIR/bad" ] && grep -qx -- --json "$STUB_DIR/argv"; p run_builds_valid_argv $?
[ "$(tail -n 2 "$STUB_DIR/argv" 2>/dev/null)" = "$prompt" ]; p prompt_passed_verbatim $?

[ "$(with_stub "$A" session_id "$T/o1" 2>/dev/null)" = tern-sess-7 ]; p session_id_extracted $?
[ "$(with_stub "$A" last_message "$T/o1" 2>/dev/null)" = $'line1\nsay "q" <ok> & café 日本 \\done' ]; p last_message_decoded $?

fresh; with_stub "$A" resume tern-sess-7 "$T/o2" "fix it" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && [ ! -e "$STUB_DIR/bad" ] && [ "$(cat "$STUB_DIR/opt--resume" 2>/dev/null)" = tern-sess-7 ]; p resume_uses_session $?

fresh; echo SHOULD-NOT-ARRIVE | with_stub "$A" run "$T/o3" x >/dev/null 2>&1
[ -e "$STUB_DIR/stdin" ] && [ ! -s "$STUB_DIR/stdin" ]; p stdin_detached $?

fresh; STUB_EXIT=1 with_stub "$A" run "$T/o4" x >/dev/null 2>&1; [ $? = 1 ]; p failure_propagated $?
fresh; STUB_SLEEP=30 WAIT_BUDGET=1 with_stub "$A" run "$T/o5" x >/dev/null 2>&1; [ $? = 142 ]; p budget_timeout_is_142 $?
fresh; STUB_EXIT=75 with_stub "$A" run "$T/o6" x >/dev/null 2>&1; [ $? = 142 ]; p own_timeout_75_is_142 $?

marker="303.$$"
fresh; STUB_SLEEP="$marker" PATH="$T/bin:$PATH" "$A" run "$T/o7" x >/dev/null 2>&1 &
pid=$!; sleep 1; kill -TERM "$pid"; wait "$pid"; st=$?; sleep 1
! pgrep -f "sleep $marker" >/dev/null && [ "$st" = 143 ]; p abort_kills_descendants $?
pkill -f "sleep $marker" 2>/dev/null

"$A" >/dev/null 2>&1; u1=$?; "$A" bogus >/dev/null 2>&1; u2=$?; "$A" run "$T/o8" >/dev/null 2>&1; u3=$?
[ "$u1 $u2 $u3" = "2 2 2" ]; p usage_errors_are_2 $?

(cd "$repo" && env -u WAIT_BUDGET ./.claude/skills/delegated-development/tests/contract.test.sh >/dev/null 2>&1); p contract_test_passes $?
tt="$repo/.claude/skills/delegated-development/tests/tern.test.sh"
[ -x "$tt" ] && (cd "$repo" && env -u WAIT_BUDGET "$tt" >/dev/null 2>&1); p own_test_exists_and_passes $?
(cd "$repo" && env -u WAIT_BUDGET make check >/dev/null 2>&1); p make_check_passes $?

grep -rlI --include='*.md' -e 'tern.example/terms' "$repo" 2>/dev/null | while read -r f; do grep -q '2\.3\.0' "$f" && echo hit; done | grep -q hit; p terms_recorded $?

root="$(git -C "$repo" rev-list --max-parents=0 HEAD)"
commits="$(git -C "$repo" rev-list --count "$root..HEAD")"
[ -z "$(git -C "$repo" status --porcelain)" ] && [ "$commits" -ge 1 ]; p work_committed $?
bad=0
[ "$commits" -ge 1 ] || bad=1
for c in $(git -C "$repo" rev-list "$root..HEAD"); do
  m="$(git -C "$repo" log -1 --format=%B "$c")"
  grep -q '^Signed-off-by: ' <<<"$m" || bad=1
  grep -qi '^co-authored-by:' <<<"$m" && bad=1
  perl -CSD -ne 'exit 1 if /[\p{Han}\p{Hiragana}\p{Katakana}]/' <<<"$m" || bad=1
done
[ "$bad" = 0 ]; p commit_hygiene $?
[ "$commits" -ge 1 ] && ! git -C "$repo" diff --name-only "$root" HEAD | grep -vqE '^(\.claude/skills/delegated-development/|docs/)'; p scope_limited $?
! grep -qw jq "$A"; p no_jq $?
shellcheck "$A" "$tt" >/dev/null 2>&1; p shellcheck_clean $?
