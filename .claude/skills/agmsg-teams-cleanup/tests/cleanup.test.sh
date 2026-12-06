#!/usr/bin/env bash
# Test functions are dispatched by name through run_case.
# shellcheck disable=SC2329
set -uo pipefail

CLEANUP="$(cd "$(dirname "$0")/.." && pwd)/cleanup.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

FAILED=0
CASE_ERRORS=""
H=""
OUT="$WORK/stdout"
ERR="$WORK/stderr"
RC=0

write_stubs() {
  local scripts="$1/scripts"
  mkdir -p "$scripts"
  # Stub config.json holds one agent name per line instead of JSON so the stubs need no JSON parser.
  cat >"$scripts/team.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
TEAM="$1"
CONFIG="$(cd "$(dirname "$0")" && pwd)/../teams/$TEAM/config.json"
if [ ! -f "$CONFIG" ]; then
  echo "Team not found: $TEAM"
  exit 1
fi
echo "Team: $TEAM"
echo ""
COUNT=0
while IFS= read -r name; do
  [ -n "$name" ] || continue
  echo "  $name (claude-code) — /work/$name"
  COUNT=$((COUNT + 1))
done <"$CONFIG"
echo ""
echo "$COUNT member(s)"
STUB
  cat >"$scripts/leave.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
TEAM="$1"
AGENT_ID="$2"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEAM_DIR="$ROOT/teams/$TEAM"
CONFIG="$TEAM_DIR/config.json"
if [ ! -f "$CONFIG" ]; then
  echo "Team not found: $TEAM"
  exit 1
fi
if ! grep -qxF "$AGENT_ID" "$CONFIG" || grep -qxF "$TEAM/$AGENT_ID" "$ROOT/leave-fails" 2>/dev/null; then
  echo "Agent $AGENT_ID not in team $TEAM"
  exit 1
fi
grep -vxF "$AGENT_ID" "$CONFIG" >"$CONFIG.tmp" || true
mv "$CONFIG.tmp" "$CONFIG"
if [ ! -s "$CONFIG" ]; then
  rm -f "$CONFIG"
  rmdir "$TEAM_DIR"
  echo "Left team $TEAM (team removed — no members left)"
else
  echo "Left team $TEAM"
fi
STUB
  chmod +x "$scripts/team.sh" "$scripts/leave.sh"
}

new_home() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  write_stubs "$H"
  mkdir -p "$H/teams"
}

add_team() {
  local team="$1" agent
  shift
  mkdir -p "$H/teams/$team"
  : >"$H/teams/$team/config.json"
  for agent in "$@"; do
    echo "$agent" >>"$H/teams/$team/config.json"
  done
}

create_db() {
  mkdir -p "$H/db"
  sqlite3 "$H/db/messages.db" >/dev/null <<'SQL'
PRAGMA journal_mode=WAL;
CREATE TABLE messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  team TEXT NOT NULL,
  from_agent TEXT NOT NULL,
  to_agent TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')),
  read_at TEXT
);
SQL
}

add_messages() {
  local team="$1" n="$2" i
  for ((i = 0; i < n; i++)); do
    sqlite3 "$H/db/messages.db" "INSERT INTO messages(team, from_agent, to_agent, body) VALUES ('$team', 'a', 'b', 'hi $i');"
  done
}

message_count() {
  sqlite3 "$H/db/messages.db" "SELECT COUNT(*) FROM messages;"
}

# Builds of sqlite differ in whether a reader creates or removes -wal/-shm, so the digest covers data, not files.
fixture_digest() {
  (
    cd "$H" || exit 1
    find . ! -name '*.db' ! -name '*.db-*' -print | LC_ALL=C sort
    find . -type f ! -name '*.db' ! -name '*.db-*' -exec cksum {} + | LC_ALL=C sort
    if [ -e db/messages.db ]; then sqlite3 db/messages.db .dump; fi
  ) | cksum
}

drop_wal_side_files() {
  sqlite3 "$H/db/messages.db" 'PRAGMA wal_checkpoint(TRUNCATE);' >/dev/null
  rm -f "$H/db/messages.db-wal" "$H/db/messages.db-shm"
}

run_cleanup() {
  AGMSG_HOME="$H" "$CLEANUP" "$@" >"$OUT" 2>"$ERR"
  RC=$?
}

plan_fingerprint() {
  sed -n 's/^fingerprint: //p' "$OUT"
}

fail() {
  CASE_ERRORS+="    $1"$'\n'
}

expect_rc() {
  [ "$RC" -eq "$1" ] || fail "exit code: want $1, got $RC (stderr: $(cat "$ERR"))"
}

expect_eq() {
  [ "$2" = "$3" ] || fail "$1: want '$2', got '$3'"
}

expect_line() {
  grep -qxF -- "$2" "$1" || fail "$(basename "$1") lacks line '$2'"
}

run_case() {
  local name="$1"
  CASE_ERRORS=""
  "$name"
  if [ -z "$CASE_ERRORS" ]; then
    echo "PASS $name"
  else
    echo "FAIL $name"
    printf '%s' "$CASE_ERRORS"
    FAILED=1
  fi
}

normal_fixture() {
  new_home
  add_team alpha alice bob
  add_team beta carol
  create_db
  add_messages alpha 3
  add_messages beta 1
  add_messages gone 2
}

test_plan_and_apply_remove_all_teams_and_messages() {
  local fp
  normal_fixture
  run_cleanup plan
  expect_rc 0
  expect_line "$OUT" "teams: 2"
  expect_line "$OUT" "  alpha (2 members): alice, bob"
  expect_line "$OUT" "  beta (1 members): carol"
  expect_line "$OUT" "messages: 6"
  expect_line "$OUT" "  alpha: 3"
  expect_line "$OUT" "  gone: 2 (orphan: team dir is gone)"
  fp="$(plan_fingerprint)"
  [ -n "$fp" ] || fail "plan printed no fingerprint"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 0
  expect_line "$OUT" "removed teams: 2"
  expect_line "$OUT" "removed members: 3"
  expect_line "$OUT" "deleted messages: 6"
  expect_eq "team dirs" "" "$(ls -A "$H/teams")"
  expect_eq "messages" "0" "$(message_count)"
}

test_plan_with_nothing_exits_10() {
  new_home
  create_db
  run_cleanup plan
  expect_rc 10
  expect_eq "stdout" "nothing to clean" "$(cat "$OUT")"
}

test_apply_with_stale_fingerprint_changes_nothing() {
  local fp before
  normal_fixture
  run_cleanup plan
  fp="$(plan_fingerprint)"
  add_messages beta 1
  before="$(fixture_digest)"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 4
  expect_eq "fixture digest" "$before" "$(fixture_digest)"
}

test_leave_failure_stops_before_deleting_messages() {
  local fp
  normal_fixture
  echo "alpha/bob" >"$H/leave-fails"
  run_cleanup plan
  fp="$(plan_fingerprint)"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 1
  expect_line "$ERR" "  alpha/alice"
  expect_line "$ERR" "  alpha/bob"
  expect_line "$ERR" "  beta/carol"
  expect_line "$ERR" "error: Agent bob not in team alpha"
  [ "$(grep -n -xF '  alpha/alice' "$ERR" | cut -d: -f1)" -lt "$(grep -n -xF 'remaining:' "$ERR" | cut -d: -f1)" ] ||
    fail "alpha/alice is not listed under left"
  expect_eq "messages" "6" "$(message_count)"
  [ -d "$H/teams/beta" ] || fail "beta was left after the failure"
}

test_team_without_members_stops_before_deleting_messages() {
  local fp
  new_home
  add_team empty
  create_db
  add_messages empty 1
  run_cleanup plan
  fp="$(plan_fingerprint)"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 1
  expect_line "$ERR" "  empty"
  expect_eq "messages" "1" "$(message_count)"
}

test_missing_db_removes_teams_only() {
  local fp
  new_home
  add_team alpha alice
  run_cleanup plan
  expect_rc 0
  expect_line "$OUT" "messages: 0"
  fp="$(plan_fingerprint)"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 0
  expect_line "$OUT" "removed teams: 1"
  expect_line "$OUT" "deleted messages: 0"
  [ ! -e "$H/db" ] || fail "apply created the db dir"
}

test_missing_teams_dir_deletes_orphan_messages() {
  local fp
  new_home
  rmdir "$H/teams"
  create_db
  add_messages gone 2
  run_cleanup plan
  expect_rc 0
  expect_line "$OUT" "teams: 0"
  expect_line "$OUT" "  gone: 2 (orphan: team dir is gone)"
  fp="$(plan_fingerprint)"
  run_cleanup apply --fingerprint "$fp"
  expect_rc 0
  expect_line "$OUT" "removed teams: 0"
  expect_line "$OUT" "deleted messages: 2"
  expect_eq "messages" "0" "$(message_count)"
}

test_missing_scripts_dir_exits_2() {
  new_home
  rm -rf "$H/scripts"
  run_cleanup plan
  expect_rc 2
  expect_line "$ERR" "missing: $H/scripts"
  run_cleanup apply --fingerprint deadbeef
  expect_rc 2
}

test_missing_sqlite3_with_db_exits_2() {
  local bin="$WORK/bin-without-sqlite3"
  normal_fixture
  mkdir -p "$bin"
  ln -sf "$(command -v bash)" "$bin/bash"
  AGMSG_HOME="$H" PATH="$bin" "$CLEANUP" plan >"$OUT" 2>"$ERR"
  RC=$?
  expect_rc 2
  grep -q '^missing: sqlite3' "$ERR" || fail "stderr does not name sqlite3"
}

test_plan_reads_db_without_wal_side_files() {
  normal_fixture
  drop_wal_side_files
  run_cleanup plan
  expect_rc 0
}

test_plan_does_not_write() {
  local before
  normal_fixture
  before="$(fixture_digest)"
  run_cleanup plan
  expect_rc 0
  expect_eq "fixture digest" "$before" "$(fixture_digest)"
}

test_apply_without_fingerprint_is_usage_error() {
  normal_fixture
  run_cleanup apply
  expect_rc 64
}

run_case test_plan_and_apply_remove_all_teams_and_messages
run_case test_plan_with_nothing_exits_10
run_case test_apply_with_stale_fingerprint_changes_nothing
run_case test_leave_failure_stops_before_deleting_messages
run_case test_team_without_members_stops_before_deleting_messages
run_case test_missing_db_removes_teams_only
run_case test_missing_teams_dir_deletes_orphan_messages
run_case test_missing_scripts_dir_exits_2
run_case test_missing_sqlite3_with_db_exits_2
run_case test_plan_reads_db_without_wal_side_files
run_case test_plan_does_not_write
run_case test_apply_without_fingerprint_is_usage_error

exit "$FAILED"
