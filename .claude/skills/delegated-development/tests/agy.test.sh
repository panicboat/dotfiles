#!/usr/bin/env bash
# SC1091: assert.sh resolves relative to $0.
# shellcheck disable=SC1091
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
ADAPTER="$(dirname "$0")/../adapters/agy.sh"

T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR"
trap 'rm -rf "$T"' EXIT

cat >"$STUB_DIR/agy" <<'STUBEOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/argv"
cat >"$STUB_DIR/stdin"
if [ "${STUB_NO_INIT:-0}" != 1 ]; then
  echo '{"event":"init","conversation_id":"stub-conv-1","init":{"cwd":"/x","tools":["run_command"]}}'
fi
if [ -n "${STUB_SLEEP:-}" ]; then sleep "$STUB_SLEEP"; fi
if [ "${STUB_NO_RESULT:-0}" != 1 ]; then
  printf '{"event":"result","result":{"conversation_id":"stub-conv-1","status":"SUCCESS","response":%s,"num_turns":1}}\n' \
    "${STUB_RESPONSE:-\"stub final message\"}"
fi
exit "${STUB_EXIT:-0}"
STUBEOF
chmod +x "$STUB_DIR/agy"
PATH="$STUB_DIR:$PATH"

assert_eq stub_shadows_real_agy "$STUB_DIR/agy" "$(command -v agy)"

"$ADAPTER" run "$T/out" "hello"; assert_eq run_exit 0 "$?"
assert_eq run_builds_print_argv "$(printf -- '--output-format\nstream-json\n-p\nhello')" "$(cat "$STUB_DIR/argv")"

"$ADAPTER" resume stub-conv-1 "$T/out2" "fix it"
assert_eq resume_builds_conversation_argv "$(printf -- '--output-format\nstream-json\n--conversation\nstub-conv-1\n-p\nfix it')" "$(cat "$STUB_DIR/argv")"

assert_eq session_id_reads_init_event stub-conv-1 "$("$ADAPTER" session_id "$T/out")"
assert_eq last_message_reads_response "stub final message" "$("$ADAPTER" last_message "$T/out")"

STUB_RESPONSE='"line1\nsay \"hi\" \u003cok\u003e \u0026 \ud83d\ude00 \\done 日本語\n"' "$ADAPTER" run "$T/out10" x
assert_eq last_message_decodes_response $'line1\nsay "hi" <ok> & 😀 \\done 日本語' "$("$ADAPTER" last_message "$T/out10")"

# SC2016: single-quoted $HOME is the literal prompt under test.
# shellcheck disable=SC2016
p=$'line1\nsay "hi" $HOME it\'s'
"$ADAPTER" run "$T/out3" "$p"
assert_eq prompt_is_passed_verbatim "$p" "$(tail -n 2 "$STUB_DIR/argv")"

mkdir -p "$T/with space"
"$ADAPTER" run "$T/with space/out" x
assert_eq out_path_with_spaces stub-conv-1 "$("$ADAPTER" session_id "$T/with space/out")"

STUB_SLEEP=30 WAIT_BUDGET=1 "$ADAPTER" run "$T/out6" x
assert_eq session_id_survives_timeout stub-conv-1 "$("$ADAPTER" session_id "$T/out6")"
"$ADAPTER" last_message "$T/out6" >/dev/null; assert_eq last_message_without_result_fails 1 "$?"

STUB_NO_INIT=1 "$ADAPTER" run "$T/out7" x
"$ADAPTER" session_id "$T/out7" >/dev/null; assert_eq session_id_missing_fails 1 "$?"

finish
