---
name: agmsg-teams-cleanup
description: agmsg の全 team と全 messages を一括で cleanup する。user が明示指示したときのみ動く。承認後、全 team を member 全 leave で解散して team dir を消し、messages.db の全 row を削除する。個別 team を残す UI は持たない brute 用途。
---

# agmsg-teams-cleanup

## When to use

user が agmsg の全 team と全 messages の削除を明示的に指示したときだけ使う。
個別 team や特定 message を残したい場合はこの skill を使わず、agmsg 純正 script（`leave.sh` 等）を使うよう user に伝える。

## Workflow

`<SKILL_DIR>` は Skill tool がこの skill の読み込み時に表示する base directory の絶対パスに置き換える。

1. `"<SKILL_DIR>/cleanup.sh" plan` を実行する
   - 終了コード 10（`nothing to clean`）なら、掃除対象なしと報告して終了する
   - 0 以外（10 を除く）なら、stderr を user に報告して終了する
2. AskUserQuestion で、plan の出力全文を質問文に含め、「全部消す」「キャンセル」の 2 択で承認を求める
   - 「キャンセル」なら何も実行せず終了する
3. 「全部消す」なら `"<SKILL_DIR>/cleanup.sh" apply --fingerprint <plan 出力最終行の fingerprint>` を実行する
   - 終了コード 4 なら、plan 以降に状態が変わったことを報告し、手順 1 からやり直すか user に AskUserQuestion で確認する
   - 終了コード 1 なら、stderr（leave 済み・残り・エラー）をそのまま報告して終了する。messages は削除されていない
4. 終了コード 0 なら、apply の出力（削除した team 数・member 数・message 数）を報告する

## Safety

backup は取らない。user が明示指示した全消しであり、残骸を残すことは skill の目的に反するため。
