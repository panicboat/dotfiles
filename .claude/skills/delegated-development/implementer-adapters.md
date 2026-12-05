# Implementer Adapters

## Adapter Contract

各 adapter は `adapters/<cli>.sh`（`<cli>` は CLI の実行ファイル名）で、subcommand `detect`・`run <out> <prompt>`・`resume <session_id> <out> <prompt>`・`session_id <out>`・`last_message <out>` を実装する。
全 adapter に共通の振る舞い（usage の終了コード・打ち切りの 142・中断時の子孫プロセス停止・stdin の切り離し・`-` で始まる prompt の拒否・jq 不使用）は `tests/contract.test.sh` が検証する。

- CLI 自身の打ち切り表現（専用の終了コード等）は 142 に正規化する。契約テストは CLI ごとの表現を知らないので、adapter ごとのテストで検証する
- JSON 文字列のデコードが要る場合は perl core の `JSON::PP` を使う（`bound.pl` が perl を前提にしているため新しい依存にならない）

## Adding an Adapter

CLI を adapter に加える前に、テストで確かめられない次の 3 点を確かめる。満たさない CLI は Terms Check の表に「不採用」の行だけを追加する。

1. 利用規約が、別の AI エージェント（Claude Code）から非対話モードで無人・反復起動することを禁じていない
2. 再開用のセッション ID でセッションを再開すると文脈が保たれる
3. worktree 内で `git commit -s` まで完了できる

満たしたら `adapters/<cli>.sh`、`tests/<cli>.test.sh`（stub CLI で引数の組み立て・`session_id` と `last_message` の抽出を検証する）、Terms Check の表の 1 行を追加し、`make test` を通す。

## Terms Check

CLI 1 つにつき 1 行。

| CLI | version | checked | 判定 | 参照 |
|---|---|---|---|---|
| codex | 0.169.0 | 2026-11-20 | 採用（公式 docs がスクリプト / CI 用途を案内） | https://developers.openai.com/codex/noninteractive |
| agy | 1.5.20 | 2026-12-03 | 採用（Terms Section 6 が headless での tool / subagent 呼び出しを permitted としている） | https://antigravity.google/terms , https://antigravity.google/docs/faq |

codex adapter は `~/.codex/config.toml` の `approval_policy = "never"` と `sandbox_mode = "danger-full-access"` を前提とし、skill はこれらのフラグを渡さない（`workspace-write` では worktree 内の commit が `.git/worktrees/<name>/index.lock` で失敗する）。

agy adapter は `~/.gemini/antigravity-cli/settings.json` の `"toolPermission": "always-proceed"` を前提とし、skill は許可系のフラグを渡さない。
Antigravity Terms Section 6 は、無改変の harness を "calling it as a tool or subagent from another harness" することを permitted とし、OAuth トークン等の第三者ソフトでの直接利用・runtime の改変や迂回・raw model proxy 化・entitlement の共有を禁じている。
