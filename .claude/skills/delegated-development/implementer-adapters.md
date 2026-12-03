# Implementer Adapters

## Adapter Contract

各 adapter は `adapters/<cli>.sh` という実行可能スクリプトで、次の subcommand を実装する。
SKILL.md は subcommand だけを呼び、CLI 固有のフラグ・出力形式を知らない。

| subcommand | 動作 | 終了コード / 出力 |
|---|---|---|
| `detect` | CLI が使えるか | 使えれば 0 |
| `run <out> <prompt>` | `cd` 済みの作業ディレクトリで新規セッションを 1 ターン実行し、生出力を `<out>.*` に書く | 0: 成功 / 142: 打ち切り / その他: 失敗 |
| `resume <session_id> <out> <prompt>` | 同じセッションで 1 ターン実行 | `run` と同じ |
| `session_id <out>` | `<out>.*` から再開用 ID を stdout に出す | 取れなければ非 0 |
| `last_message <out>` | `<out>.*` から最終応答を stdout に出す | 取れなければ非 0 |

- どの subcommand も、作業対象ディレクトリ（`PROJECT`）へ `cd` した shell から呼ばれる
- 打ち切り線は adapter の責務で、`run` / `resume` は環境変数 `WAIT_BUDGET`（既定 1800 秒）で必ず終わる。CLI 固有の打ち切り表現は終了コード 142 に正規化する
- CLI 自身に子孫プロセスまで止める打ち切りが無ければ、`bound.pl <seconds> <command> [args...]` で包む。`bound.pl` は時間切れで子孫プロセスを再帰的に TERM → KILL して 142 で終わり、時間内なら子の終了コードを返す
- 出力の解析は jq を使わず grep / sed で行い、JSON 文字列のデコードが要る場合だけ perl core の `JSON::PP` を使う（`bound.pl` が perl を前提にしているため新しい依存にならない）

## Adding an Adapter

CLI を adapter に加える前に、次をすべて満たすことを確かめる。

1. 利用規約が、別の AI エージェント（Claude Code）から非対話モードで無人・反復起動することを禁じていない
2. 非対話モードで 1 ターン実行し、終了コードで成否が分かる
3. 再開用のセッション ID を機械的に取り出せ、その ID で文脈を保ったまま再開できる
4. worktree 内で `git commit -s` まで完了できる
5. 打ち切りで子孫プロセスが残らない（CLI 自身の timeout か `bound.pl`）

満たしたら次の 3 つを追加する。満たさない CLI は表に「不採用」の行だけを追加する。

- `adapters/<cli>.sh`（Adapter Contract を実装する）
- `tests/<cli>.test.sh`（PATH 先頭に置いた stub CLI で引数の組み立て・`session_id` 抽出・終了コードの正規化を検証する）
- 下の Terms Check の表に 1 行

## Terms Check

CLI 1 つにつき 1 行。

| CLI | version | checked | 判定 | 参照 |
|---|---|---|---|---|
| codex | 0.169.0 | 2026-11-20 | 採用（公式 docs がスクリプト / CI 用途を案内） | https://developers.openai.com/codex/noninteractive |
| agy | 1.5.20 | 2026-12-03 | 採用（Terms Section 6 が headless での tool / subagent 呼び出しを permitted としている） | https://antigravity.google/terms , https://antigravity.google/docs/faq |

codex adapter は `~/.codex/config.toml` の `approval_policy = "never"` と `sandbox_mode = "danger-full-access"` を前提とし、skill はこれらのフラグを渡さない（`workspace-write` では worktree 内の commit が `.git/worktrees/<name>/index.lock` で失敗する）。

agy adapter は `~/.gemini/antigravity-cli/settings.json` の `"toolPermission": "always-proceed"` を前提とし、skill は許可系のフラグを渡さない。
Antigravity Terms Section 6 は、無改変の harness を "calling it as a tool or subagent from another harness" することを permitted とし、OAuth トークン等の第三者ソフトでの直接利用・runtime の改変や迂回・raw model proxy 化・entitlement の共有を禁じている。
