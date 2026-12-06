#!/usr/bin/env bash
set -euo pipefail

AGMSG_HOME="${AGMSG_HOME:-$HOME/.agents/skills/agmsg}"
SCRIPTS_DIR="$AGMSG_HOME/scripts"
TEAMS_DIR="$AGMSG_HOME/teams"
DB="$AGMSG_HOME/db/messages.db"
TAB=$'\t'

EXIT_LEAVE_FAILED=1
EXIT_PREREQUISITE=2
EXIT_STALE=4
EXIT_NOTHING=10
EXIT_USAGE=64

usage() {
  echo "usage: cleanup.sh plan | cleanup.sh apply --fingerprint <hash>" >&2
  exit "$EXIT_USAGE"
}

check_prerequisites() {
  if [ ! -d "$SCRIPTS_DIR" ]; then
    echo "missing: $SCRIPTS_DIR" >&2
    exit "$EXIT_PREREQUISITE"
  fi
  if [ -e "$DB" ] && ! command -v sqlite3 >/dev/null 2>&1; then
    echo "missing: sqlite3 (required to read $DB)" >&2
    exit "$EXIT_PREREQUISITE"
  fi
}

db_query() {
  # Not -readonly: a read-only connection cannot create the -shm a WAL database needs, and fails with code 14.
  sqlite3 -bail -separator "$TAB" -cmd ".timeout 5000" "$DB" "$1"
}

take_snapshot() {
  local dir team out line agent
  SNAP_TEAMS=""
  SNAP_MEMBERS=""
  SNAP_COUNTS=""
  SNAP_TOTAL=0
  for dir in "$TEAMS_DIR"/*/; do
    [ -d "$dir" ] || continue
    team="$(basename "$dir")"
    if ! out="$("$SCRIPTS_DIR/team.sh" "$team" 2>&1)"; then
      echo "team.sh failed for $team: $out" >&2
      return 1
    fi
    SNAP_TEAMS+="$team"$'\n'
    while IFS= read -r line; do
      case "$line" in
        "  "*)
          agent="${line#  }"
          # Member lines are "  <name> (<types>) — <project>"; the name cannot contain " (".
          agent="${agent%% (*}"
          SNAP_MEMBERS+="$team$TAB$agent"$'\n'
          ;;
      esac
    done <<<"$out"
  done
  if [ -e "$DB" ]; then
    SNAP_COUNTS="$(db_query "SELECT team, COUNT(*) FROM messages GROUP BY team ORDER BY team;")" || return 1
    [ -z "$SNAP_COUNTS" ] || SNAP_COUNTS+=$'\n'
    SNAP_TOTAL="$(db_query "SELECT COUNT(*) FROM messages;")" || return 1
  fi
}

line_count() {
  if [ -z "$1" ]; then
    echo 0
  else
    printf '%s' "$1" | grep -c ''
  fi
}

hash_stdin() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | cut -d' ' -f1
  else
    # FALLBACK: cksum is POSIX and always present when shasum (perl) is not installed.
    cksum | tr ' ' '-'
  fi
}

snapshot_fingerprint() {
  printf 'teams\n%smembers\n%scounts\n%stotal\t%s\n' \
    "$SNAP_TEAMS" "$SNAP_MEMBERS" "$SNAP_COUNTS" "$SNAP_TOTAL" | hash_stdin
}

members_of() {
  local team="$1" t agent
  while IFS="$TAB" read -r t agent; do
    if [ "$t" = "$team" ]; then
      printf '%s\n' "$agent"
    fi
  done <<<"$SNAP_MEMBERS"
}

print_summary() {
  local team members n team_name count
  echo "teams: $(line_count "$SNAP_TEAMS")"
  while IFS= read -r team; do
    [ -n "$team" ] || continue
    members="$(members_of "$team")"
    n="$(line_count "$members")"
    printf '  %s (%s members): %s\n' "$team" "$n" "$(printf '%s' "$members" | paste -sd, - | sed 's/,/, /g')"
  done <<<"$SNAP_TEAMS"
  echo "messages: $SNAP_TOTAL"
  while IFS="$TAB" read -r team_name count; do
    [ -n "$team_name" ] || continue
    if printf '%s' "$SNAP_TEAMS" | grep -qxF -- "$team_name"; then
      printf '  %s: %s\n' "$team_name" "$count"
    else
      printf '  %s: %s (orphan: team dir is gone)\n' "$team_name" "$count"
    fi
  done <<<"$SNAP_COUNTS"
}

cmd_plan() {
  take_snapshot || exit 1
  if [ -z "$SNAP_TEAMS" ] && [ "$SNAP_TOTAL" -eq 0 ]; then
    echo "nothing to clean"
    exit "$EXIT_NOTHING"
  fi
  print_summary
  echo "fingerprint: $(snapshot_fingerprint)"
}

print_pairs() {
  local label="$1" pairs="$2" team agent
  echo "$label:"
  [ -n "$pairs" ] || { echo "  (none)"; return; }
  while IFS="$TAB" read -r team agent; do
    if [ -n "$team" ]; then
      printf '  %s/%s\n' "$team" "$agent"
    fi
  done <<<"$pairs"
}

cmd_apply() {
  local expected="" team agent out left="" remaining leftover="" deleted=0
  if [ "${1:-}" != "--fingerprint" ] || [ -z "${2:-}" ] || [ $# -ne 2 ]; then
    usage
  fi
  expected="$2"

  take_snapshot || exit 1
  if [ "$(snapshot_fingerprint)" != "$expected" ]; then
    echo "state changed since plan; nothing was written. Run plan again." >&2
    exit "$EXIT_STALE"
  fi

  remaining="$SNAP_MEMBERS"
  while IFS="$TAB" read -r team agent; do
    [ -n "$team" ] || continue
    if ! out="$("$SCRIPTS_DIR/leave.sh" "$team" "$agent" 2>&1)"; then
      echo "leave.sh failed for $team/$agent; messages were not deleted." >&2
      print_pairs "left" "$left" >&2
      print_pairs "remaining" "$remaining" >&2
      echo "error: $out" >&2
      exit "$EXIT_LEAVE_FAILED"
    fi
    left+="$team$TAB$agent"$'\n'
    remaining="${remaining#*$'\n'}"
  done <<<"$SNAP_MEMBERS"

  # leave.sh removes a team dir only when its last member leaves, so a team with no members survives.
  while IFS= read -r team; do
    if [ -n "$team" ] && [ -d "$TEAMS_DIR/$team" ]; then
      leftover+="  $team"$'\n'
    fi
  done <<<"$SNAP_TEAMS"
  if [ -n "$leftover" ]; then
    printf 'team dirs still exist after all members left; messages were not deleted:\n%s' "$leftover" >&2
    exit "$EXIT_LEAVE_FAILED"
  fi

  if [ -e "$DB" ]; then
    deleted="$(sqlite3 -bail -cmd ".timeout 5000" "$DB" "DELETE FROM messages; SELECT changes();")"
  fi
  echo "removed teams: $(line_count "$SNAP_TEAMS")"
  echo "removed members: $(line_count "$SNAP_MEMBERS")"
  echo "deleted messages: $deleted"
}

main() {
  local cmd="${1:-}"
  [ $# -gt 0 ] && shift
  case "$cmd" in
    plan) [ $# -eq 0 ] || usage; check_prerequisites; cmd_plan ;;
    apply) check_prerequisites; cmd_apply "$@" ;;
    *) usage ;;
  esac
}

main "$@"
