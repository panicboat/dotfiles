#!/usr/bin/env bash
# Every adapters/<cli>.sh must satisfy these; <cli> is also the binary name the adapter runs.
# SC1091: assert.sh resolves relative to $0.
# shellcheck disable=SC1091
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
ADAPTERS_DIR="$(cd "$(dirname "$0")/../adapters" && pwd)"

T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR"
trap 'rm -rf "$T"' EXIT

for adapter in "$ADAPTERS_DIR"/*.sh; do
  cli="$(basename "$adapter" .sh)"
  rm -f "$STUB_DIR"/*
  cat >"$STUB_DIR/$cli" <<'STUBEOF'
#!/usr/bin/env bash
cat >"$STUB_DIR/stdin"
echo invoked >"$STUB_DIR/invoked"
if [ -n "${STUB_SLEEP:-}" ]; then sleep "$STUB_SLEEP"; fi
exit "${STUB_EXIT:-0}"
STUBEOF
  chmod +x "$STUB_DIR/$cli"

  PATH="$STUB_DIR:$PATH" "$adapter" detect; assert_eq "$cli.detect_with_cli" 0 "$?"
  PATH=/usr/bin:/bin "$adapter" detect; assert_eq "$cli.detect_without_cli_fails" 1 "$(( $? != 0 ))"

  "$adapter" 2>/dev/null; assert_eq "$cli.no_subcommand_is_usage" 2 "$?"
  "$adapter" bogus 2>/dev/null; assert_eq "$cli.unknown_subcommand_is_usage" 2 "$?"
  "$adapter" run "$T/o" 2>/dev/null; assert_eq "$cli.run_arity_is_usage" 2 "$?"
  "$adapter" resume s "$T/o" 2>/dev/null; assert_eq "$cli.resume_arity_is_usage" 2 "$?"
  "$adapter" session_id 2>/dev/null; assert_eq "$cli.session_id_arity_is_usage" 2 "$?"
  "$adapter" last_message 2>/dev/null; assert_eq "$cli.last_message_arity_is_usage" 2 "$?"

  PATH="$STUB_DIR:$PATH" "$adapter" run "$T/dash" "-x do it" 2>/dev/null; assert_eq "$cli.run_rejects_dash_prompt" 2 "$?"
  PATH="$STUB_DIR:$PATH" "$adapter" resume s "$T/dash" "--x" 2>/dev/null; assert_eq "$cli.resume_rejects_dash_prompt" 2 "$?"
  assert_eq "$cli.dash_prompt_never_reaches_cli" no "$([ -e "$STUB_DIR/invoked" ] && echo yes || echo no)"

  echo SHOULD-NOT-ARRIVE | PATH="$STUB_DIR:$PATH" "$adapter" run "$T/in" x
  assert_eq "$cli.stdin_is_detached" "" "$(cat "$STUB_DIR/stdin")"

  STUB_EXIT=3 PATH="$STUB_DIR:$PATH" "$adapter" run "$T/fail" x; assert_eq "$cli.failure_exit_is_propagated" 3 "$?"
  STUB_EXIT=3 PATH="$STUB_DIR:$PATH" "$adapter" resume s "$T/fail2" x; assert_eq "$cli.resume_failure_exit_is_propagated" 3 "$?"

  STUB_SLEEP=30 WAIT_BUDGET=1 PATH="$STUB_DIR:$PATH" "$adapter" run "$T/slow" x; assert_eq "$cli.timeout_returns_142" 142 "$?"
  STUB_SLEEP=30 WAIT_BUDGET=1 PATH="$STUB_DIR:$PATH" "$adapter" resume s "$T/slow2" x; assert_eq "$cli.resume_timeout_returns_142" 142 "$?"

  marker="302.$$"
  STUB_SLEEP="$marker" PATH="$STUB_DIR:$PATH" "$adapter" run "$T/abort" x &
  pid=$!
  sleep 1
  kill -TERM "$pid"
  wait "$pid"; status=$?
  sleep 1
  ! pgrep -f "sleep $marker" >/dev/null; gone=$?
  assert_eq "$cli.abort_kills_descendants" "143 0" "$status $gone"

  "$adapter" session_id "$T/missing"; assert_eq "$cli.session_id_missing_fails" 1 "$(( $? != 0 ))"
  "$adapter" last_message "$T/missing"; assert_eq "$cli.last_message_missing_fails" 1 "$(( $? != 0 ))"

  ! grep -qw jq "$adapter"; assert_eq "$cli.parses_without_jq" 0 "$?"
  [ -x "$ADAPTERS_DIR/../tests/$cli.test.sh" ]; assert_eq "$cli.has_own_test" 0 "$?"
  grep -q "^| $cli |" "$ADAPTERS_DIR/../implementer-adapters.md"; assert_eq "$cli.has_terms_check_row" 0 "$?"
done

finish
