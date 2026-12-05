#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "usage: unlinked-refs.sh <owner/repo> <comment-id or comment-url>" >&2
  exit 2
}

[ $# -eq 2 ] || usage
target="$1" comment_id="${2##*issuecomment-}"
[[ "$target" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage
[[ "$comment_id" =~ ^[0-9]+$ ]] || usage

comment="$(gh api "repos/$target/issues/comments/$comment_id" -H "Accept: application/vnd.github.html+json")" || exit 2

# Entities are decoded only after tags are gone: &#39; would read as a ref, and &lt;a&gt; as a link.
python3 -c '
import html, json, re, sys
try:
    body = json.load(sys.stdin)["body_html"]
except (ValueError, KeyError, TypeError) as e:
    print(f"unexpected API response: {e!r}", file=sys.stderr)
    sys.exit(2)
body = re.sub(r"<(a|code|pre)\b[^>]*>.*?</\1>", "", body, flags=re.S)
text = html.unescape(re.sub(r"<[^>]+>", " ", body))
refs = sorted(set(re.findall(r"[\w./-]*#\d+", text)))
for ref in refs:
    print(ref)
sys.exit(1 if refs else 0)
' <<<"$comment"
