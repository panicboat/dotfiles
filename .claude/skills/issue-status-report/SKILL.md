---
name: issue-status-report
description: Use when asked to summarize, report, or post the current status or progress of a GitHub Issue as a comment — e.g. 「Issue に現状をまとめて」「進捗を Issue に書いて」「全体像と現在地」「次に何をすればいいか」「何が残っているか」 — especially for multi-PR or multi-environment rollouts tracked in one Issue.
---

# Issue Status Report

Issue を読んだ人が「全体像と現在地」「次にやること」「残っていること」を 1 回で把握できるコメントを作り、承認を得てから投稿する。

`<SKILL_DIR>` は Skill tool がこの skill の読み込み時に表示する base directory の絶対パスを指す。
スクリプトが終了コード 2 で終わったらコマンドの失敗なので、出力をユーザーに報告して止まる。

## Workflow

完了条件: ユーザーが承認した本文が対象の Issue にコメントとして投稿され、それより前のレポートがすべて `OUTDATED` として隠されていること。

1. Issue の本文と全コメントを読む: `gh issue view <N> -R <owner/repo> --json title,body,comments`
2. 関連 PR を洗い出す。
   - 本文・コメント中の PR の URL と `<owner/repo>#<N>` 表記
   - Issue を参照した PR: `gh api repos/<owner>/<repo>/issues/<N>/timeline --paginate --jq '.[] | select(.event=="cross-referenced") | .source.issue | select(.pull_request) | .html_url'`
3. 段階を決める。設計・spec のコメントに Rollout や手順があればその順に、なければ Issue 本文の「進め方」の順に並べる。マージ後の適用・確認・後片付け（旧設定の削除など）も段階として数える。
4. 各 PR の状態を取る: `gh pr view <N> -R <owner/repo> --json state,isDraft,mergedAt,reviewDecision,statusCheckRollup,title`
5. 実環境の状態（クラスタ・クラウド・監視）を確かめられる手段があれば確かめる。確かめられなかったものは「確認していないもの」に書く。
6. [Output Contract](#output-contract) どおりに下書きをファイルに書き、`"<SKILL_DIR>/validate.py" <owner/repo> <file>` と `"<SKILL_DIR>/pr-states.py" <file>` がどちらも何も出力せず終了コード 0 になるまで直す。
7. AskUserQuestion で投稿の承認を得る。「投稿する」の選択肢の `preview` に下書きのファイルの内容を省略せずに入れ、question に `"<SKILL_DIR>/hide-past-reports.sh" <owner/repo> <N> --dry-run` の出力（隠す過去レポートの URL）を書く。修正を求められたら、下書きを直して手順 6 の検査を通し、この手順をやり直す。
   - ダイアログが開いている間は、同じターンで先に書いたテキストとツールの出力がユーザーの画面に出ないことがあるため、下書きはダイアログの中に置く。
8. 投稿の直前に手順 4 をもう一度実行し、状態が変わっていれば下書きを直して手順 6 の検査を再度通す。
9. `gh issue comment <N> -R <owner/repo> --body-file <file>` で新しいコメントとして投稿し、出力されたコメントの URL を控える。
10. `"<SKILL_DIR>/unlinked-refs.sh" <owner/repo> <comment URL>` を実行する。終了コードが 1 なら、出力された参照を `owner/repo#番号` に直し、手順 6 の検査を通してから `gh api -X PATCH repos/<owner>/<repo>/issues/comments/<comment_id> -F body=@<file>` でコメントを編集し、終了コードが 0 になるまで繰り返す。
11. `"<SKILL_DIR>/hide-past-reports.sh" <owner/repo> <N> --keep <comment URL>` で過去のレポートを隠す。終了コード 0 なら完了として投稿の URL を報告し、1 なら出力された隠れていない URL とエラーを報告に書く。

## Output Contract

本文は次の雛形どおりに書く（見出しはこの skill に限り日本語）。
時点は見出しの括弧の中だけに書く。

```markdown
## 全体像と現在地（YYYY年M月D日（曜）HH:MM JST 時点）

<現在地を 1〜2 文>
背景と設計は [設計コメント](<URL>) にあります。

| # | 段階 | PR | 状態 |
|---|---|---|---|
| 1 | <段階> | <owner/repo#番号>、<owner/repo#番号> | <状態> |

- 確認したもの: <対象>（<手段>）
- 確認していないもの: <対象か「なし」>

## 次にやること

1. <何をする>（担当: <名前か「未定」>、完了条件: <何で完了とみなすか>）
   - <補足>

## 残っていること

- <作業>
  - 待っているもの: <PR・作業・判断>

## 決まっていないこと

<決まっていない判断があるときだけこの節を置く>

- <判断>
  - 選択肢: <選択肢>
  - 判断の基準: <基準>

## 関連

- <段階の表に出していない Issue・PR・お知らせのリンク>
```

### Stage Table

状態のセルには、段階ごとに次の基準で値を選ぶ。

| 値 | 付ける段階 |
|---|---|
| `✅ 完了` | 終わった段階 |
| `👉 現在地` | 今手を動かすべき段階。並行して進められる段階が複数あれば、それぞれに付ける |
| `⏳ 進行中` | レビュー中・CI 待ちなど、手を離れて結果を待っている段階 |
| `⏸️ <段階の番号か owner/repo#番号> の<完了・適用・マージ>待ち` | 前の段階や PR を待っている段階 |
| `未着手` | 待つものはないが、まだ手を付けていない段階 |

## Common Mistakes

| 症状 | 直し方 |
|---|---|
| PR の一覧だけで、マージ後の適用・確認・削除が見えない | 手順 3 のとおり、マージ後の作業も段階の表の行にする |
| 今すぐやる作業と、待ちの作業が同じ節にある | 着手できるものは「次にやること」に実行する順で、それより後の作業と待っている作業は「残っていること」に置く |
| 「本番の設定はまだ変わっていない」など、確かめていない推論を断定している | 「確認していないもの」に書くか、確かめてから書く |
| 背景・問題・方針を設計コメントから書き写している | 設計コメントへのリンク 1 行にする |
| `validate.py` が状態・PR のセルの補足（Draft・承認済み・plan の件数・一部の進み具合）を指摘した | 一部だけ終わった段階は終わった分と残りの分で行を分け、PR の状態や plan の内容は「次にやること」の該当項目の下の階層に書く |
| 承認を求めるときに、下書きのファイルのパス・変わった点の要約・一部の行だけを見せている | 手順 7 のとおり、下書きのファイルの内容を省略せずに `preview` に入れる |
| 別リポジトリの Issue・PR を `#番号` で書いている | `owner/repo#番号` で書く。GitHub は `#番号` をコメントのあるリポジトリの番号として解釈し、スクリプトでは書き手の意図を判別できない |
