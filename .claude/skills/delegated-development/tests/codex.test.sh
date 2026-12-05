#!/usr/bin/env bash
# SC1091: assert.sh resolves relative to $0.
# shellcheck disable=SC1091
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
ADAPTER="$(dirname "$0")/../adapters/codex.sh"

T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR"
trap 'rm -rf "$T"' EXIT

cat >"$STUB_DIR/codex" <<'STUBEOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_DIR/argv"
cat >"$STUB_DIR/stdin"
prev=
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then echo "stub final message" >"$arg"; fi
  prev="$arg"
done
if [ -n "${STUB_SLEEP:-}" ]; then sleep "$STUB_SLEEP"; fi
if [ "${STUB_NO_THREAD:-0}" != 1 ]; then echo '{"type":"thread.started","thread_id":"stub-thread-1"}'; fi
exit "${STUB_EXIT:-0}"
STUBEOF
chmod +x "$STUB_DIR/codex"
PATH="$STUB_DIR:$PATH"

assert_eq stub_shadows_real_codex "$STUB_DIR/codex" "$(command -v codex)"

"$ADAPTER" run "$T/out" "hello"; assert_eq run_exit 0 "$?"
assert_eq run_builds_exec_argv "$(printf 'exec\n--json\n-o\n%s\nhello' "$T/out.last")" "$(cat "$STUB_DIR/argv")"

"$ADAPTER" resume stub-thread-1 "$T/out2" "fix it"
assert_eq resume_builds_resume_argv "$(printf 'exec\nresume\nstub-thread-1\n--json\n-o\n%s\nfix it' "$T/out2.last")" "$(cat "$STUB_DIR/argv")"

assert_eq session_id_reads_thread_started stub-thread-1 "$("$ADAPTER" session_id "$T/out")"
assert_eq last_message_reads_last_file "stub final message" "$("$ADAPTER" last_message "$T/out")"

# SC2016: single-quoted $HOME is the literal prompt under test.
# shellcheck disable=SC2016
p=$'line1\nsay "hi" $HOME it\'s'
"$ADAPTER" run "$T/out3" "$p"
assert_eq prompt_is_passed_verbatim "$p" "$(tail -n 2 "$STUB_DIR/argv")"

mkdir -p "$T/with space"
"$ADAPTER" run "$T/with space/out" x
assert_eq out_path_with_spaces stub-thread-1 "$("$ADAPTER" session_id "$T/with space/out")"

STUB_NO_THREAD=1 "$ADAPTER" run "$T/out7" x
"$ADAPTER" session_id "$T/out7" >/dev/null; assert_eq session_id_missing_fails 1 "$?"

finish
