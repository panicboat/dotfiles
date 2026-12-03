# Antigravity CLI Adapter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** delegated-development の implementer として `agy` を選べるように `adapters/agy.sh` を追加し、関連ドキュメントを現在の規約に合わせる。

**Architecture:** `adapters/agy.sh` は `adapters/codex.sh` と同じ構造で、`bound.pl` で包んだ `agy --output-format stream-json -p` を 1 ターン実行し、出力を `<out>.jsonl` に書く。`session_id` は先頭の `init` イベント、`last_message` は `result` イベントの `response` から取り出す。

**Tech Stack:** bash, perl（`bound.pl` と JSON 文字列のデコードに core module `JSON::PP`）, grep / sed, agy 1.5.20

**Spec:** `docs/superpowers/specs/2026-12-03-agy-adapter-design.md`

## Global Constraints

- 作業ディレクトリ: `/Users/takanokenichi/GitHub/panicboat/dotfiles/.worktrees/feat-agy-adapter`（ブランチ `feat/agy-adapter`）。以下のパスはここからの相対パス
- skill のディレクトリ: `.claude/skills/delegated-development/`（以下 `<SKILL>`）
- コミットは `git commit -s`、`Co-Authored-By` を付けない、メッセージは英語
- コードコメントは 1 行で Why not だけを書く。ドキュメントは見出し英語・本文日本語
- agy に許可系フラグ（`--dangerously-skip-permissions`・`--mode`・`--sandbox`）とモデル指定（`--model`）を渡さない
- adapter は Antigravity の資格情報ファイル（`~/.gemini/oauth_creds.json` 等）を読まない
- jq を使わない。新しい依存を足さない（perl は `bound.pl` が前提にしている）

### Measured agy 1.5.20 stream-json format

計画作成時に実測した形式（1 行 1 イベント）。stub はこの形に合わせる。

```
{"event":"init","conversation_id":"cd015451-...","init":{"cwd":"...","tools":[...]}}
{"event":"step_update","step_update":{"conversation_id":"cd015451-...","step_index":1,"state":"ACTIVE","step_type":"agent_response","text_delta":"alpha\nsay \"h"}}
{"event":"result","result":{"conversation_id":"cd015451-...","status":"SUCCESS","response":"alpha\nsay \"hi\"\n","duration_seconds":7.2,"num_turns":1,"usage":{...}}}
```

- `-p` は値を取るフラグなので、`--output-format stream-json` は `-p` より前に置く（`agy -p --output-format stream-json "x"` は exit 2 で拒否される）
- `--conversation <id>` で再開すると同じ `conversation_id` で `init` から出力され、前ターンの文脈を保つ
- stdin を渡しても prompt に連結されない

## Review Focus

- 打ち切り（142）で終わったターンでも `session_id` が取れること（Await 4 の打ち切り後 resume が依存する）→ Task 1 `session_id_survives_timeout`
- `response` 内の `\n`・`\"`・`\\`・`<` と生の日本語が元の文字列に戻ること（Go の JSON encoder は `<` `>` `&` を `<` 等にする）→ Task 1 `last_message_decodes_response`
- 打ち切りで `result` イベントが無いとき `last_message` が非 0 で終わること → Task 1 `last_message_without_result_fails`
- Abort（adapter への TERM）で agy の子孫プロセスが残らないこと → Task 1 `abort_kills_descendants`
- 失敗したターンが終了コード 0 で終わる（`status` が `SUCCESS` 以外）かどうか → Task 2 Step 5 で実測して記録する

---

### Task 1: agy adapter

**Files:**
- Create: `<SKILL>/adapters/agy.sh`（実行権限付き）
- Create: `<SKILL>/tests/agy.test.sh`（実行権限付き）

**Interfaces:**
- Consumes: `<SKILL>/bound.pl <seconds> <command> [args...]`（時間切れで子孫を TERM → KILL して 142、時間内なら子の終了コード）、`<SKILL>/tests/assert.sh`（`assert_eq name expected actual`・`finish`）
- Produces: `adapters/agy.sh detect | run <out> <prompt> | resume <session_id> <out> <prompt> | session_id <out> | last_message <out>`（`implementer-adapters.md` の Adapter Contract）

- [ ] **Step 1: Write the failing test `<SKILL>/tests/agy.test.sh`**

`tests/codex.test.sh` と同じ構成（`$T` に stub、`PATH` 先頭に stub、`trap` で削除）にする。stub `agy` の動作:

- 引数を 1 行 1 つで `$STUB_DIR/argv` に、stdin を `$STUB_DIR/stdin` に書く
- `STUB_NO_INIT=1` でなければ `{"event":"init","conversation_id":"stub-conv-1","init":{"cwd":"/x","tools":["run_command"]}}` を出す
- `STUB_SLEEP` があれば sleep する
- `STUB_NO_RESULT=1` でなければ `{"event":"result","result":{"conversation_id":"stub-conv-1","status":"SUCCESS","response":<STUB_RESPONSE の値、既定 "stub final message">,"num_turns":1}}` を出す（`STUB_RESPONSE` は JSON 文字列リテラルそのもの）
- `STUB_EXIT`（既定 0）で終わる

assertions（名前・期待値）:

| name | 内容 | expected |
|---|---|---|
| `stub_shadows_real_agy` | `command -v agy` | `$STUB_DIR/agy` |
| `run_exit` | `run "$T/out" hello` の終了コード | `0` |
| `run_builds_print_argv` | argv | `--output-format` / `stream-json` / `-p` / `hello`（改行区切り） |
| `resume_builds_conversation_argv` | `resume stub-conv-1 "$T/out2" "fix it"` の argv | `--output-format` / `stream-json` / `--conversation` / `stub-conv-1` / `-p` / `fix it` |
| `session_id_reads_init_event` | `session_id "$T/out"` | `stub-conv-1` |
| `last_message_reads_response` | `last_message "$T/out"` | `stub final message` |
| `last_message_decodes_response` | `STUB_RESPONSE='"line1\nsay \"hi\" <ok> \\done 日本語\n"'` で run した後の `last_message` | `$'line1\nsay "hi" <ok> \\done 日本語'`（`$(...)` で末尾改行は落ちる） |
| `prompt_is_passed_verbatim` | `$'line1\nsay "hi" $HOME it\'s'` を run した argv の末尾 2 行 | 同じ文字列 |
| `out_path_with_spaces` | `"$T/with space/out"` に run した後の `session_id` | `stub-conv-1` |
| `stdin_is_detached` | `echo SHOULD-NOT-ARRIVE \| run ...` 後の `$STUB_DIR/stdin` | 空（ファイルは存在する） |
| `failure_exit_is_propagated` | `STUB_EXIT=3` の run の終了コード | `3` |
| `timeout_returns_142` | `STUB_SLEEP=30 WAIT_BUDGET=1` の run の終了コード | `142` |
| `session_id_survives_timeout` | 上の打ち切った run の `session_id` | `stub-conv-1` |
| `last_message_without_result_fails` | 上の打ち切った run の `last_message` の終了コード | `1` |
| `abort_kills_descendants` | `tests/codex.test.sh` と同じ手順（marker 付き sleep を background で run → 1 秒後に TERM → 生存確認） | `143 0` |
| `session_id_missing_fails` | `STUB_NO_INIT=1` の run 後の `session_id` の終了コード | `1` |
| `last_message_missing_fails` | 存在しない `<out>` の `last_message` の終了コード | `1` |
| `detect_finds_agy` / `detect_without_agy` | `detect` / `PATH=/usr/bin:/bin` での `detect` | `0` / `1` |
| `run_missing_prompt` / `unknown_subcommand` | `run "$T/out8"` / `bogus` の終了コード | `2` / `2` |

- [ ] **Step 2: Run test to verify it fails**

Run: `bash .claude/skills/delegated-development/tests/agy.test.sh`
Expected: `adapters/agy.sh` が無いため FAIL 行が出て、最終行が `N/M passed`（N < M）、終了コード非 0

- [ ] **Step 3: Implement `<SKILL>/adapters/agy.sh`**

`adapters/codex.sh` を雛形にする（`BOUND`・`WAIT_BUDGET`・`usage`・`case` の構造と引数検査を揃える）。

- `detect`: `command -v agy >/dev/null`
- `run`: `exec "$BOUND" "$WAIT_BUDGET" agy --output-format stream-json -p "$prompt" </dev/null >"$out.jsonl"`
- `resume`: `run` の `-p` の前に `--conversation "$session_id"` を入れる
- `session_id`: `grep -m1 '"event" *: *"init"' "$1.jsonl"` の行から `sed` で `conversation_id` の値を取り出す。空なら exit 1
- `last_message`: `"$1.jsonl"` の最後の `"event":"result"` 行を `perl -MJSON::PP` でデコードし、`result.response` を UTF-8 で出力する。行が無い・`response` が無い・空なら exit 1。`decode_json` 用の 1 行コメント（JSON 文字列のエスケープ復元を sed で書かない理由: `\uXXXX` を含むため）を付ける

- [ ] **Step 4: Run tests to verify they pass**

Run: `bash .claude/skills/delegated-development/tests/agy.test.sh && bash .claude/skills/delegated-development/tests/codex.test.sh && bash .claude/skills/delegated-development/tests/bound.test.sh`
Expected: 3 本とも最終行が `M/M passed`、終了コード 0

Run: `shellcheck .claude/skills/delegated-development/adapters/agy.sh .claude/skills/delegated-development/tests/agy.test.sh`
Expected: 出力なし・終了コード 0（shellcheck が無ければ `bash -n` で代え、その旨を report に書く）

- [ ] **Step 5: Commit**

```bash
git add .claude/skills/delegated-development/adapters/agy.sh .claude/skills/delegated-development/tests/agy.test.sh
git commit -s -m "feat(skills): add Antigravity CLI adapter to delegated-development"
```

### Task 2: Live verification and documentation

**Files:**
- Modify: `<SKILL>/implementer-adapters.md`（Adapter Contract の解析ルールの行、Terms Check の agy 行、表下の agy の段落）
- Modify: `<SKILL>/SKILL.md:3`（description）
- Modify: `docs/superpowers/specs/2026-11-20-delegated-development-design.md:72,193-195`

**Interfaces:**
- Consumes: Task 1 の `adapters/agy.sh`

- [ ] **Step 1: Prepare a scratch repository with a worktree**

`mktemp -d` 配下に `git init` したリポジトリを作り、空 commit の後 `git worktree add -b probe <dir>/wt` する。以下 `<WT>` はその worktree、`<A>` は `adapters/agy.sh` の絶対パス。

- [ ] **Step 2: Condition 2 and 3 (one turn, session id, resume)**

Run: `cd <WT> && WAIT_BUDGET=600 <A> run <WT>/../o1 "Reply with the single word ok. Do not use any tools."; echo "exit=$?"; <A> session_id <WT>/../o1; <A> last_message <WT>/../o1`
Expected: `exit=0`、UUID 形式の ID、`ok`

Run: `cd <WT> && WAIT_BUDGET=600 <A> resume <上の ID> <WT>/../o2 "What single word did you reply with last time? Answer with that word only. Do not use any tools."; echo "exit=$?"; <A> last_message <WT>/../o2`
Expected: `exit=0`、`ok`

- [ ] **Step 3: Condition 4 (commit inside a worktree)**

Run: `cd <WT> && WAIT_BUDGET=600 <A> run <WT>/../o3 "Create a file named a.txt containing hello, then run git add a.txt and git commit -s -m 'test: add a.txt'. Then exit."; echo "exit=$?"; git -C <WT> log -1 --format='%s%n%(trailers:key=Signed-off-by)'`
Expected: `exit=0`、`test: add a.txt` と `Signed-off-by:` 行

- [ ] **Step 4: Condition 5 (timeout leaves no descendants)**

Run: `cd <WT> && WAIT_BUDGET=20 <A> run <WT>/../o4 "Run the shell command sleep 187 in the foreground and wait for it to finish, then reply done."; echo "exit=$?"; sleep 3; pgrep -fl 'sleep 187' || echo none; <A> session_id <WT>/../o4`
Expected: `exit=142`、`none`、UUID 形式の ID

- [ ] **Step 5: Failure exit code**

Run: `cd <WT> && WAIT_BUDGET=120 <A> resume 00000000-0000-0000-0000-000000000000 <WT>/../o5 "Reply ok."; echo "exit=$?"; grep '"event":"result"' <WT>/../o5.jsonl | grep -o '"status":"[^"]*"'`
Expected: 終了コードと status を記録する（合否判定なし）。終了コードが 0 なら、その事実を Step 6 の段落に 1 文で書く

Step 2〜5 のコマンドと出力を report file にそのまま貼る（PR description に転記する）。期待と違う結果が出たら DONE にせず、出力を添えて BLOCKED を報告する。

- [ ] **Step 6: Update `implementer-adapters.md`**

- Adapter Contract の「出力の解析は jq を使わず grep / sed で行う（新しい依存を足さない）」を「出力の解析は jq を使わず grep / sed で行い、JSON 文字列のデコードが要る場合だけ perl core の `JSON::PP` を使う（`bound.pl` が perl を前提にしているため新しい依存にならない）」にする
- Terms Check の agy 行を `| agy | 1.5.20 | 2026-12-03 | 採用（Terms Section 6 が headless での tool / subagent 呼び出しを permitted としている） | https://antigravity.google/terms , https://antigravity.google/docs/faq |` にする
- 表下の agy の 2 段落を次の内容に書き換える: agy adapter は `~/.gemini/antigravity-cli/settings.json` の `"toolPermission": "always-proceed"` を前提とし、skill は許可系フラグを渡さない。Terms Section 6 は無改変の harness を "calling it as a tool or subagent from another harness" することを permitted とし、OAuth トークン等の第三者ソフトでの直接利用・runtime の改変や迂回・raw model proxy 化・entitlement の共有を禁じている。Step 5 で終了コード 0 だった場合はその 1 文

- [ ] **Step 7: Update `SKILL.md` description and the 2026-11-20 spec**

- `SKILL.md:3` の「（adapter: 現在は Codex）」を「（adapter: Codex・Antigravity CLI）」にする
- spec の 72 行目「Antigravity CLI（`agy`）は adapter にしない（Adding an Adapter 参照）」を削除する
- spec の 193〜195 行を「Antigravity CLI（`agy` 1.5.20）は 1〜5 を満たし、adapter にしている。[Antigravity Terms](https://antigravity.google/terms) Section 6 と [FAQ](https://antigravity.google/docs/faq) が無改変の harness を headless で他の harness から tool / subagent として呼ぶことを permitted としている（2026-12-03 確認）。」に置き換える

Run: `grep -rn '不採用\|現在は Codex\|adapter にしない' .claude/skills/delegated-development docs/superpowers/specs/2026-11-20-delegated-development-design.md`
Expected: 出力なし

- [ ] **Step 8: Commit**

```bash
git add .claude/skills/delegated-development/implementer-adapters.md .claude/skills/delegated-development/SKILL.md docs/superpowers/specs/2026-11-20-delegated-development-design.md
git commit -s -m "docs(skills): mark Antigravity CLI as an adopted delegated-development adapter"
```
