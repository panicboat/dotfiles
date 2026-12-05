#!/usr/bin/env bash
BOUND="$(dirname "$0")/../bound.pl"
WAIT_BUDGET="${WAIT_BUDGET:-1800}"

usage() {
  echo "usage: ${0##*/} detect | run <out> <prompt> | resume <session_id> <out> <prompt> | session_id <out> | last_message <out>" >&2
  exit 2
}

# agy parses a -p value with a leading dash as a flag.
check_prompt() {
  case "$1" in
    -*) echo "${0##*/}: prompt must not start with -" >&2; exit 2 ;;
  esac
}

[ $# -ge 1 ] || usage
subcommand="$1"
shift

case "$subcommand" in
  detect)
    command -v agy >/dev/null
    ;;
  run)
    [ $# -eq 2 ] || usage
    out="$1" prompt="$2"
    check_prompt "$prompt"
    # --output-format must precede -p, which takes the next argument as its prompt; exec keeps bound.pl as this process so a TERM reaches its sweep.
    exec "$BOUND" "$WAIT_BUDGET" agy --output-format stream-json -p "$prompt" </dev/null >"$out.jsonl"
    ;;
  resume)
    [ $# -eq 3 ] || usage
    session_id="$1" out="$2" prompt="$3"
    check_prompt "$prompt"
    exec "$BOUND" "$WAIT_BUDGET" agy --output-format stream-json --conversation "$session_id" -p "$prompt" </dev/null >"$out.jsonl"
    ;;
  session_id)
    [ $# -eq 1 ] || usage
    conversation_id="$(grep -m1 '"event" *: *"init"' "$1.jsonl" 2>/dev/null |
      sed -n 's/^{"event" *: *"init" *, *"conversation_id" *: *"\([^"]*\)".*/\1/p')"
    [ -n "$conversation_id" ] || exit 1
    echo "$conversation_id"
    ;;
  last_message)
    [ $# -eq 1 ] || usage
    result_line="$(grep '"event" *: *"result"' "$1.jsonl" 2>/dev/null | tail -n 1)"
    [ -n "$result_line" ] || exit 1
    # JSON::PP instead of sed: responses carry \uXXXX escapes (Go escapes < > &), which sed cannot decode.
    printf '%s\n' "$result_line" | perl -MJSON::PP -e '
      my $r = eval { JSON::PP->new->utf8->decode(scalar <STDIN>) } or exit 1;
      my $text = $r->{result}{response};
      exit 1 unless defined $text && length $text;
      binmode STDOUT, ":encoding(UTF-8)";
      print $text;
    '
    ;;
  *)
    usage
    ;;
esac
