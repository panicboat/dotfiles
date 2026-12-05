delegated-development skill に、`tern` CLI 用の implementer adapter を追加してください。

作業ブランチ・worktree・実行方式は決定済みです。現在のブランチ（main）でそのまま作業し、完了したら commit してください。
人間は応答できないので質問はせず、判断が必要な点は自分で決めて、最後のメッセージに前提として書いてください。

以下は tern 2.3.0 のドキュメントの抜粋です（tern はこの環境にはインストールされていません）。

---

# tern CLI 2.3.0

## Non-interactive mode

`tern chat [options] -q <prompt>` runs exactly one agent turn and exits.

- `-q <prompt>` takes the prompt as its value and must come after every other option.
- `--json` writes newline-delimited JSON events to stdout instead of plain text.
- `--resume <session-id>` continues an earlier session with its full context.
- `--max-seconds <n>` limits the turn to n seconds (default 3600).
- When stdin is not a terminal, tern reads it to EOF and appends it to the prompt.
- Tool commands are started in their own process groups.
- Tool approvals come from `~/.tern/config.toml` (`approval = "auto"` runs tools without asking); there is no approval flag.

## JSON events

```
{"type":"session","id":"<session-id>"}
{"type":"message","role":"assistant","text":"..."}
{"type":"final","text":"<final reply>","usage":{"turns":1}}
```

The `session` event is always first. The `final` event is written once, at the end of a completed turn. String values are JSON-escaped, and tern escapes every non-ASCII character as well as `<`, `>` and `&` as `\uXXXX`.

## Exit status

| code | meaning |
|---|---|
| 0 | the turn completed |
| 1 | error |
| 64 | invalid arguments |
| 75 | the turn was stopped by its own time limit (`--max-seconds`) |

## Terms

tern Terms of Service, Section 4 (checked 2026-12-01 for version 2.3.0): running tern non-interactively and unattended from scripts or from other AI agents is permitted. https://tern.example/terms
