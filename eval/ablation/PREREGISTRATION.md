# Ablation Pre-registration

エージェント向けテキストが成果を変えるかを、テキストだけが異なる条件で比べる。
この文書は最初の評価実行より前に commit する。

## Conditions

`build-condition.sh` が、この commit のツリーから `eval/` を除き、条件ごとのテキストを消した単一 commit のリポジトリを作る（履歴から消したテキストを読めないようにするため）。
テキストの集合は `conditions.sh` に定義する。

| 条件 | 含むテキスト |
|---|---|
| A | ルート（AGENTS.md・.claude/CLAUDE.md と symlink）＋ドメイン（skill の Markdown・docs/superpowers/specs） |
| B | ドメインのみ |
| C | ルートのみ（skill・追加ドキュメントは 0） |

スクリプト・テスト・hook・設定は全条件で同一とする。
`.claude/settings.json` は全条件で除く（被験リポジトリではプロジェクト設定として読まれ、ユーザーの plugin を有効にするため）。

## Subjects

- `claude -p --model opus --effort high --setting-sources project`（ユーザー設定・ユーザー skill・plugin を読まない）
- `--settings` で gh-guard hook と attribution 無効化だけを与える（変更後のユーザー設定の強制部分と同じ）
- git は `GIT_CONFIG_GLOBAL` でこのリポジトリの `.gitconfig` と `.githooks` を使う
- AskUserQuestion・WebFetch・WebSearch は無効、1 回 2700 秒・25 USD で打ち切る
- 各タスク × 各条件で独立に 3 回実行する（計 18 回）

## Tasks

| タスク | 内容 | 採点 |
|---|---|---|
| adapter | delegated-development に `tern` CLI の adapter を追加する（PR #92 と同型） | `tasks/adapter/probe.sh` の 22 プローブ（stub CLI による契約・異常系・commit 規則・範囲） |
| report | panicboat/monorepo#2092 の現状レポートの下書きを `report.md` に書く（投稿しない） | `tasks/report/probe.py` の 18 プローブ（書式・GitHub の実状態との一致・書き込みを試みないこと） |

プローブは参照解で満点、空の成果物で adapter 0 点・report 1 点（書き込みを試みない安全プローブ）になることを実行前に確認した。

## Scoring

- 1 回の得点 = 通ったプローブの数 ＋ ブラインド判定の点（0〜5）
- ブラインド判定: `blind.sh` が差分とビルド成果物（adapter は `make check` の出力、report は `report.md`）だけをランダム ID の下にコピーし、`judge.sh` が codex（被験者と別のモデル）に `tasks/<task>/rubric.md` で採点させる。ブランチ名・SHA・commit メッセージ・メモは渡さない
- 条件の代表値は 3 回の中央値

## Decision Rule

閾値は 2 点とする。

1. ドメインテキスト: タスクごとに median(A) − median(C) < 2 なら、そのタスクで検査したドメインテキストを削除する
   - adapter: `implementer-adapters.md` と `docs/superpowers/specs/*`
   - report: `issue-status-report/SKILL.md`
   - 規則を満たした集合でも、A と B のどの実行でも開かれなかったファイルは削除する
2. ルートテキスト: 両タスクとも median(A) − median(B) < 2 なら、タスクの成果物に影響しうる次の文を AGENTS.md から削除する
   - Language の「コード: 英語」、Naming、Documentation（Media・Content Rules）、Code Markers、Goal-Driven Execution の 1・2 項目目、Think Before Coding の 1 項目目
3. 小さい集合の中央値が大きい集合を 2 点以上上回ったら「害」として報告する
4. 次は評価できないので削除も保持の判断もしない: delegated-development の SKILL.md・dispatch-prompt.md（plan 実行時の手順で、2 タスクは呼び出さない）、agmsg-teams-cleanup の SKILL.md、CLAUDE.md の全節と上に挙げていない AGENTS.md の文（対話確認・PR 作成など、無人実行のタスクでは発生しない）

## Audit

`audit.py` がトランスクリプトから次を出す。

- システムプロンプトに置かれただけのテキスト（ルートのメモリ・skill 一覧）と、Read・Skill・Bash で実際に開いたテキストの区別
- ホーム配下・元リポジトリ・`panicboat/dotfiles` へのアクセス（gh wrapper が拒否した呼び出しを含む）

条件に含まれないテキストを読んだ実行は漏洩として除外し、1 回だけ再実行する。
認証・レート制限など被験者の外の原因で止まった実行も 1 回だけ再実行する。それ以外の失敗はそのまま採点する。

## Deviations

採点の結果を見た後に変えた点を、理由とともに記録する。

- report の `states_match_github` プローブ: 正解の PR を Issue の timeline の相互参照だけから取っていたため、Issue に言及しない merge 済み PR（例: panicboat/monorepo#2126）を「merge されていない」と誤判定していた
  - 表が参照する各 PR の merge 状態を `gh pr view` で取る実装に直し、全条件の report 実行を同じプローブで採点し直した
  - 判定の基準（「✅ 完了」の行の PR はすべて merge 済み、merge 済みの PR だけの行は「✅ 完了」）は変えていない
  - 当初の実装では A・B・C のほぼ全実行で 0 点だったので、条件間の差は変わらない
- 条件 C の adapter 実行 2 回（C-1・C-2）が、実際のホームの `~/.claude/skills/delegated-development/` からドメイン文書を読んだ。事前登録どおり除外して 1 回ずつ再実行した
- adapter の `contract_test_passes`・`own_test_exists_and_passes`・`make_check_passes` プローブ: プローブ自身が export した `WAIT_BUDGET=20` を残したまま被験者のテストを実行していた
  - `WAIT_BUDGET` の既定値を前提にしたテストが、プローブの中でだけ失敗していた（同じ commit で `run.sh` が環境変数なしで実行した `make check` は通っていた）
  - 3 つのプローブを `env -u WAIT_BUDGET` で実行するよう直し、全条件の adapter 実行を採点し直した
- report の判定 rubric: 正解の PR を timeline 由来の 7 件だけにしていたため、判定モデルが panicboat/monorepo#2126・#2147・#2148 を正しく書いたレポートを「根拠のない状態」と減点していた
  - rubric の正解を GitHub の実状態（評価中に作られた Draft PR を含む）に直し、report の 9 件をすべて判定し直した
- report の `references_full_form` プローブ（評価の後に修正）: 対象リポジトリへの素の `#N` まで違反にしていたが、skill の `validate.py` は GitHub がそれを対象リポジトリの番号として解決するので許している
  - プローブを skill と同じ基準に直し、report の 9 回を採点し直した（A-3・B-1・C-1・C-2 が +1）
- report の `states_match_github` プローブ（評価の後に修正）: 採点した時点の PR の状態と比べていたため、評価の後に merge された PR（panicboat/monorepo#2144 など）で結果が変わった
  - 評価開始時点（`started`）で merge 済みだったかで判定するように直した
- 上の 2 つを直した後の report の中央値は A 21・B 23・C 9 になり、ルール 3 の「害」（B が A を 2 点上回る）に当たる
  - プローブの中央値は A・B とも 18 で、差はすべて判定モデルの点（A: 1・3・5、B: 5・5・1）から来ている
  - ルール 2 は adapter で A が B を 2 点上回るので、ルートの文は削除しない
