# dotfiles

Configure with [ansible](https://github.com/panicboat/ansible)

## Dev Containers

dev container の作成時に `devcontainer/install.sh` を実行し、AI エージェントの CLI・設定・plugin を揃える。
対象リポジトリの `devcontainer.json` は変更しない。

### Setup

VS Code のユーザー設定に次を書くと、すべての dev container に適用される。

```jsonc
"dotfiles.repository": "panicboat/dotfiles",
"dotfiles.installCommand": "devcontainer/install.sh"
```

devcontainer CLI では次のオプションを付ける。

```bash
devcontainer up --workspace-folder . \
  --dotfiles-repository https://github.com/panicboat/dotfiles.git \
  --dotfiles-install-command devcontainer/install.sh
```

### What It Sets Up

- `.claude`・`.codex`・`.gemini`・`.githooks`・`AGENTS.md` 以下の追跡ファイルを `~` に symlink する
- `.gitconfig` は `include.path` で読み込む
  - VS Code がコンテナにコピーした `~/.gitconfig`（credential helper を含む）を残すため
- `claude`・`codex`・`agy` のうち、PATH にないものを公式のインストーラで `~/.local/bin` に入れる
- `.claude/settings.json` の `extraKnownMarketplaces` を登録し、`enabledPlugins` の plugin をインストールする
- 失敗したステップがあっても残りを実行し、最後に `install.sh: failed steps: ...` を出して exit 1 で終わる

次は持ち込まない。

- `.zshrc`・`.aws`・`.script`・`.config`（Mac / Homebrew 前提のため）
- python3 などの前提ツール（python3 がなければ hooks は動かず、警告を出す）
- ログイン状態

### After Creating a Container

1. `claude`・`codex`・`agy` をそれぞれ起動してログインする
2. Codex の plugin をインストールする（marketplace の取得にログインが必要なため、スクリプトでは入れない）

   ```bash
   codex plugin add superpowers@openai-curated
   ```

### Updating

作成済みのコンテナに dotfiles の変更を反映するときは、pull してからスクリプトを再実行する。

```bash
git -C ~/dotfiles pull && ~/dotfiles/devcontainer/install.sh
```
