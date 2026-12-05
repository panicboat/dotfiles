#!/usr/bin/env bash
# SC1091: assert.sh resolves relative to $0.
# shellcheck disable=SC1091
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$TESTS_DIR/../hide-past-reports.sh"

T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR/bin"
trap 'rm -rf "$T"' EXIT
ln -s "$TESTS_DIR/gh-stub.py" "$STUB_DIR/bin/gh"
PATH="$STUB_DIR/bin:$PATH"

U=https://github.com/panicboat/dotfiles/issues/7
cat >"$STUB_DIR/pages.json" <<JSON
[
  {"data":{"repository":{"issue":{"comments":{"nodes":[
    {"id":"C1","url":"$U#issuecomment-1","isMinimized":false,"body":"## 全体像と現在地（2026年12月1日（火）10:00 JST 時点）\n..."},
    {"id":"C2","url":"$U#issuecomment-2","isMinimized":false,"body":"a regular comment"},
    {"id":"C3","url":"$U#issuecomment-3","isMinimized":true,"body":"## 全体像と現在地（2026年11月1日（日）10:00 JST 時点）"}
  ],"pageInfo":{"hasNextPage":true,"endCursor":"x"}}}}}},
  {"data":{"repository":{"issue":{"comments":{"nodes":[
    {"id":"C4","url":"$U#issuecomment-4","isMinimized":false,"body":"## 全体像と現在地（2026年12月3日（木）10:00 JST 時点）"},
    {"id":"C5","url":"$U#issuecomment-5","isMinimized":false,"body":"## 全体像と現在地（2026年12月5日（土）10:00 JST 時点）"}
  ],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}}
]
JSON

reset_stub() { rm -f "$STUB_DIR/calls" "$STUB_DIR/minimized" "$STUB_DIR/fail_ids"; }
mutations() { grep -c '"id=' "$STUB_DIR/calls" || true; }

assert_eq stub_shadows_real_gh "$STUB_DIR/bin/gh" "$(command -v gh)"

reset_stub
out="$("$SCRIPT" panicboat/dotfiles 7 --dry-run)"; code=$?
assert_eq dry_run_exit 0 "$code"
assert_eq dry_run_lists_visible_reports_across_pages "$(printf '%s\n' "$U#issuecomment-1" "$U#issuecomment-4" "$U#issuecomment-5")" "$out"
assert_eq dry_run_does_not_mutate 0 "$(mutations)"
query_call="$(head -n 1 "$STUB_DIR/calls")"
for arg in '"--paginate"' '"--slurp"' '"owner=panicboat"' '"repo=dotfiles"' '"number=7"'; do
  assert_eq "query_passes_$arg" 1 "$(grep -c -F -- "$arg" <<<"$query_call")"
done

reset_stub
out="$("$SCRIPT" panicboat/dotfiles 7 --keep "$U#issuecomment-5" --dry-run)"
assert_eq dry_run_excludes_keep "$(printf '%s\n' "$U#issuecomment-1" "$U#issuecomment-4")" "$out"

reset_stub
out="$("$SCRIPT" panicboat/dotfiles 7 --keep "$U#issuecomment-5")"; code=$?
assert_eq hide_exit 0 "$code"
assert_eq hide_prints_hidden_urls "$(printf '%s\n' "$U#issuecomment-1" "$U#issuecomment-4")" "$out"
assert_eq hide_minimizes_all_but_keep "$(printf '%s\n' C1 C4)" "$(cat "$STUB_DIR/minimized")"
assert_eq hide_uses_outdated_classifier 2 "$(grep -c 'classifier: OUTDATED' "$STUB_DIR/calls")"
assert_eq hide_requeries_after_mutation 2 "$(grep -vc '"id=' "$STUB_DIR/calls")"

reset_stub
"$SCRIPT" panicboat/dotfiles 7 --keep "$U#issuecomment-999" >/dev/null 2>"$T/err"; code=$?
assert_eq unknown_keep_exit 1 "$code"
assert_eq unknown_keep_does_not_mutate 0 "$(mutations)"
assert_eq unknown_keep_message "--keep $U#issuecomment-999 is not among the visible reports" "$(cat "$T/err")"

reset_stub
echo C4 >"$STUB_DIR/fail_ids"
"$SCRIPT" panicboat/dotfiles 7 --keep "$U#issuecomment-5" >/dev/null 2>"$T/err"; code=$?
assert_eq failed_mutation_exit 1 "$code"
assert_eq failed_mutation_reports_remaining_and_error "$(printf '%s\n' "still visible: $U#issuecomment-4" "error: $U#issuecomment-4: GraphQL: boom")" "$(cat "$T/err")"
assert_eq failed_mutation_still_hides_others C1 "$(cat "$STUB_DIR/minimized")"

reset_stub
"$SCRIPT" panicboat/dotfiles 7 >/dev/null; code=$?
assert_eq without_keep_hides_every_report_exit 0 "$code"
assert_eq without_keep_hides_every_report "$(printf '%s\n' C1 C4 C5)" "$(cat "$STUB_DIR/minimized")"
out="$("$SCRIPT" panicboat/dotfiles 7)"; code=$?
assert_eq no_reports_left_exit 0 "$code"
assert_eq no_reports_left_prints_nothing "" "$out"
reset_stub

STUB_QUERY_FAIL=1 "$SCRIPT" panicboat/dotfiles 7 --dry-run >/dev/null 2>&1; code=$?
assert_eq query_failure_exit 2 "$code"

"$SCRIPT" panicboat 7 >/dev/null 2>&1; assert_eq usage_rejects_target_without_repo 2 "$?"
"$SCRIPT" panicboat/dotfiles x >/dev/null 2>&1; assert_eq usage_rejects_non_numeric_issue 2 "$?"
"$SCRIPT" panicboat/dotfiles 7 --keep >/dev/null 2>&1; assert_eq usage_rejects_keep_without_url 2 "$?"
"$SCRIPT" panicboat/dotfiles 7 --bogus >/dev/null 2>&1; assert_eq usage_rejects_unknown_flag 2 "$?"

finish
