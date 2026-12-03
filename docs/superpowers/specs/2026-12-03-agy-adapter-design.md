# Antigravity CLI Adapter Design

## Intent

delegated-development の implementer として Antigravity CLI（`agy`）を選べるようにする。
Prerequisites は `adapters/*.sh detect` で使える CLI を列挙し、2 個以上なら AskUserQuestion で選ばせるため、`adapters/agy.sh` を足すと codex と並んで選択肢に出る。

2026-11-20 時点では Antigravity Terms Section 6 が第三者ツール経由のアクセスを停止事由にしていたため不採用にした。
2026-12-03 時点の [Antigravity Terms](https://antigravity.google/terms) Section 6 と [FAQ](https://antigravity.google/docs/faq) は、無改変の harness を headless（`agy -p`）で "calling it as a tool or subagent from another harness" することを permitted としている。
禁止は OAuth トークン等の第三者ソフトでの直接利用・runtime の改変や迂回・raw model proxy 化・entitlement の共有で、違反時は Antigravity のアクセス停止（Google アカウント全体には影響しない）。

## Goals

- `adapters/agy.sh` が Adapter Contract（detect / run / resume / session_id / last_message）を実装する
- `tests/agy.test.sh` が stub CLI で引数の組み立て・`session_id` 抽出・`last_message` 抽出・終了コードの正規化を検証する
- `implementer-adapters.md`・SKILL.md の description・既存 spec の Antigravity 記述を現在の規約に合わせる

## Non-goals

- SKILL.md の Dispatch / Await / Redispatch / Batching の手順変更
- implementer のモデル指定（codex と同じく CLI の既定モデル）
- `docs/superpowers/plans/2026-11-20-delegated-development.md` の更新（当時の作業記録）

## Anti-goals

- adapter が Antigravity の OAuth 資格情報を読む・agy 以外の経路で Google の backend を叩く（規約の禁止事項）
- agy の起動に `--dangerously-skip-permissions` 等の許可系フラグを渡す（codex と同じく設定ファイル側を前提にする）

## Constraints

- 許可設定は dotfiles 管理の `.gemini/antigravity-cli/settings.json` の `"toolPermission": "always-proceed"` を前提とする
- 出力の解析は jq を使わず grep / sed で行う（Adapter Contract）
- `run` / `resume` は `WAIT_BUDGET`（既定 1800 秒）で必ず終わり、打ち切りは終了コード 142 に正規化する
- `agy` 1.5.20 で条件 2〜5 を実測し直す（前回の実測は 1.5.12）

## Approaches

1. **`bound.pl` で包み、`--output-format stream-json` で出力する**（採用）
   - 打ち切りと Abort（TaskStop の TERM）の両方で、`bound.pl` が子孫プロセスまで止める
   - conversation ID が先頭付近のイベントに出れば、打ち切られたターンでも `session_id` が取れ、Await 4 の打ち切り後 resume が codex と同じく機能する
   - 最終応答は JSON 文字列のエスケープを grep / sed で戻す必要がある
2. **agy の `--print-timeout` と `--output-format json`**
   - 終了コード 3 を 142 に読み替えるだけで済み、解析対象は 1 オブジェクト
   - TaskStop で adapter を止めたときの子孫プロセス停止に保証がなく、打ち切られたターンでは JSON が出ず `session_id` が取れない見込み
3. **`agy acp`（ACP stdio server）**
   - 常駐サーバーで、skill の「1 ターン 1 プロセス、プロセス終了を完了信号にする」前提から外れるため外した

ユーザーは 1 を選んだ。

## Design

`adapters/agy.sh` は `adapters/codex.sh` と同じ構造にする。

| subcommand | 動作 |
|---|---|
| `detect` | `command -v agy` |
| `run <out> <prompt>` | `exec "$BOUND" "$WAIT_BUDGET" agy -p --output-format stream-json "$prompt" </dev/null >"$out.jsonl"` |
| `resume <session_id> <out> <prompt>` | `run` に `--conversation "$session_id"` を加える |
| `session_id <out>` | `<out>.jsonl` から conversation ID を grep / sed で取り出す |
| `last_message <out>` | `<out>.jsonl` の最終応答（result イベント等）を取り出し、JSON 文字列のエスケープを戻して出力する |

`implementer-adapters.md` の Terms Check の agy 行を「採用」・version 1.5.20・checked 2026-12-03 に差し替え、表下の説明を採用理由（Terms Section 6 の permitted 条項）と `toolPermission` の前提に書き換える。
SKILL.md の description の「adapter: 現在は Codex」を adapter 一覧に合わせて直す。
`docs/superpowers/specs/2026-11-20-delegated-development-design.md` の Antigravity の段落を、現在の判定と参照に書き換える。

## Left to the Builder

- `stream-json` のイベント形式（conversation ID のキー名と出るタイミング、最終応答のイベント種別とキー名）を 1.5.20 で実測し、`session_id` / `last_message` の抽出と stub をそれに合わせる
- conversation ID が打ち切り前に出ない場合は、その事実を `implementer-adapters.md` に書き、Failure Modes の「`session_id` が取れない」経路で扱う（SKILL.md は変えない）
- 条件 2〜5 の実測コマンドと出力を PR description に残す
- `agy` の stdin を閉じる必要があるか（codex の `</dev/null` と同様の問題があるか）を確認し、必要なら理由を 1 行コメントで残す
