#!/usr/bin/env bash
# SC1091: assert.sh resolves relative to $0.
# shellcheck disable=SC1091
# SC1091: assert.sh resolves at run time from the repository root.
# shellcheck disable=SC1091
source "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)/tests/assert.sh"
TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$TESTS_DIR/../unlinked-refs.sh"

T="$(mktemp -d)"
STUB_DIR="$T/stub"
export STUB_DIR
mkdir -p "$STUB_DIR/bin"
trap 'rm -rf "$T"' EXIT
ln -s "$TESTS_DIR/gh-stub.py" "$STUB_DIR/bin/gh"
PATH="$STUB_DIR/bin:$PATH"

set_body_html() { python3 -c 'import json,sys; print(json.dumps({"body_html": sys.argv[1]}))' "$1" >"$STUB_DIR/comment.json"; }

assert_eq stub_shadows_real_gh "$STUB_DIR/bin/gh" "$(command -v gh)"

set_body_html '<p><a class="issue-link" href="x">panicboat/other#3</a> and <a href="y">#9</a></p>
<p>it&#39;s fine</p><pre><code>#5</code></pre><p><code>owner/repo#6</code></p>'
rm -f "$STUB_DIR/calls"
out="$("$SCRIPT" panicboat/dotfiles 123)"; code=$?
assert_eq linked_refs_exit 0 "$code"
assert_eq linked_refs_print_nothing "" "$out"
assert_eq requests_comment_endpoint 1 "$(grep -c -F '"repos/panicboat/dotfiles/issues/comments/123"' "$STUB_DIR/calls")"
assert_eq requests_rendered_html 1 "$(grep -c -F '"Accept: application/vnd.github.html+json"' "$STUB_DIR/calls")"

set_body_html '<p><a class="issue-link" href="x">panicboat/other#3</a>、#4</p>
<p>panicboat/other#10 &lt;a&gt;#11&lt;/a&gt;</p>'
out="$("$SCRIPT" panicboat/dotfiles 123)"; code=$?
assert_eq unlinked_refs_exit 1 "$code"
assert_eq unlinked_refs_are_listed "$(printf '%s\n' '#11' '#4' 'panicboat/other#10')" "$out"

rm -f "$STUB_DIR/calls"
"$SCRIPT" panicboat/dotfiles "https://github.com/panicboat/dotfiles/issues/7#issuecomment-456" >/dev/null
assert_eq comment_url_is_reduced_to_id 1 "$(grep -c -F '"repos/panicboat/dotfiles/issues/comments/456"' "$STUB_DIR/calls")"

STUB_REST_FAIL=1 "$SCRIPT" panicboat/dotfiles 123 >/dev/null 2>&1; assert_eq api_failure_exit 2 "$?"

echo '{"message":"Not Found"}' >"$STUB_DIR/comment.json"
"$SCRIPT" panicboat/dotfiles 123 >/dev/null 2>&1; assert_eq unexpected_response_exit 2 "$?"

"$SCRIPT" panicboat/dotfiles >/dev/null 2>&1; assert_eq usage_rejects_missing_id 2 "$?"
"$SCRIPT" panicboat/dotfiles abc >/dev/null 2>&1; assert_eq usage_rejects_non_numeric_id 2 "$?"

finish
