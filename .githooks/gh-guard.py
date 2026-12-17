#!/usr/bin/env python3
import base64
import json
import re
import shlex
import subprocess
import sys

TITLE_TYPE = re.compile(r"^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([^)]+\))?!?: \S")
CJK = re.compile(r"[　-〿぀-ヿ一-鿿＀-￯]")
REFERENCE = re.compile(r"(?:github\.com/)?\b([\w.-]+)/([\w.-]+)(?:#|/(?:issues|pull)/)(\d+)")
ACTIONS = ("create", "comment", "edit")
SEPARATOR_CHARS = ";&|()\n"
HEREDOC = re.compile(r"(?<!<)<<-?[ \t]*(['\"]?)(\w+)\1([^\n]*)\n.*?^\t*\2[ \t]*$", re.S | re.M)
COMMAND_POSITION_GH = re.compile(r"(?:^|[;&|(]|\$\()\s*(?:\w+=\S*\s+)*gh\s+(?:pr|issue)\s+(?:create|comment|edit)\b", re.M)
VALUE_FLAGS = {"-t": "title", "--title": "title", "-b": "body", "--body": "body", "-F": "body_file",
               "--body-file": "body_file", "-R": "repo", "--repo": "repo"}
PR_TEMPLATE_PATHS = [".github/pull_request_template.md", ".github/PULL_REQUEST_TEMPLATE.md",
                     "pull_request_template.md", "docs/pull_request_template.md"]
FALLBACK_TEMPLATE_OWNER = "panicboat"


def gh_invocations(command):
    command = HEREDOC.sub(lambda m: f"<<{m.group(2)}{m.group(3)}", command).replace("\\\n", " ")
    lexer = shlex.shlex(command, posix=True, punctuation_chars=SEPARATOR_CHARS)
    lexer.whitespace = " \t\r"
    # shlex comments swallow the trailing newline, which would hide a gh call on the next line.
    lexer.commenters = ""
    lexer.whitespace_split = True
    segment = []
    for token in list(lexer) + [";"]:
        if token and set(token) <= set(SEPARATOR_CHARS):
            while segment and re.fullmatch(r"\w+=.*", segment[0]):
                segment.pop(0)
            if len(segment) >= 3 and segment[0] == "gh" and segment[1] in ("pr", "issue") and segment[2] in ACTIONS:
                yield segment[1], segment[2], segment[3:]
            segment = []
        else:
            segment.append(token)


def parse_flags(args):
    flags = {"draft": False, "fill": False}
    i = 0
    while i < len(args):
        name, _, inline = args[i].partition("=")
        if name in VALUE_FLAGS:
            if inline or "=" in args[i]:
                flags[VALUE_FLAGS[name]] = inline
            elif i + 1 < len(args):
                i += 1
                flags[VALUE_FLAGS[name]] = args[i]
        elif name in ("-d", "--draft"):
            flags["draft"] = True
        elif name in ("-f", "--fill", "--fill-first", "--fill-verbose"):
            flags["fill"] = True
        i += 1
    return flags


def origin_repo(cwd):
    url = subprocess.run(["git", "-C", cwd, "remote", "get-url", "origin"], capture_output=True, text=True).stdout
    m = re.search(r"github\.com[:/]([\w.-]+)/([\w.-]+?)(?:\.git)?$", url.strip())
    return f"{m.group(1)}/{m.group(2)}" if m else None


def fetch(owner_repo, path):
    p = subprocess.run(["gh", "api", f"repos/{owner_repo}/contents/{path}"], capture_output=True, text=True)
    if p.returncode != 0:
        return None
    return json.loads(p.stdout)


def fetch_text(owner_repo, path):
    data = fetch(owner_repo, path)
    if isinstance(data, dict) and "content" in data:
        return base64.b64decode(data["content"]).decode()
    return None


def templates(kind, repo):
    owner = repo.split("/")[0]
    sources = [repo, f"{owner}/.github", f"{FALLBACK_TEMPLATE_OWNER}/.github"]
    for source in dict.fromkeys(sources):
        if kind == "pr":
            for path in PR_TEMPLATE_PATHS:
                text = fetch_text(source, path)
                if text is not None:
                    return f"{source}/{path}", [text]
        else:
            listing = fetch(source, ".github/ISSUE_TEMPLATE")
            if isinstance(listing, list):
                paths = [e["path"] for e in listing if e.get("type") == "file" and e["name"].endswith(".md")]
                texts = [t for t in (fetch_text(source, p) for p in paths) if t is not None]
                if texts:
                    return f"{source}/.github/ISSUE_TEMPLATE", texts
    return None, []


def headings(text):
    return re.findall(r"^## (.+?)\s*$", re.sub(r"\A---\n.*?\n---\n", "", text, flags=re.S), flags=re.M)


def template_errors(body, template):
    sections = re.split(r"^## ", template, flags=re.M)[1:]
    optional = {s.splitlines()[0].strip() for s in sections if re.search(r"(なければ|なら)消す|remove if none", s)}
    expected, actual = headings(template), headings(body)
    missing = [h for h in expected if h not in actual and h not in optional]
    unknown = [h for h in actual if h not in expected]
    order = [h for h in expected if h in actual] != actual
    errors = [f"missing heading: ## {h}" for h in missing] + [f"heading not in template: ## {h}" for h in unknown]
    return errors + (["headings are out of template order"] if order and not unknown else [])


def body_errors(body, owner):
    errors = []
    fenced = False
    for number, line in enumerate(body.splitlines(), 1):
        if line.lstrip().startswith("```"):
            fenced = not fenced
            continue
        if fenced:
            continue
        if re.search(r"。\s*\S", re.sub(r"<!--.*?-->", "", line)):
            errors.append(f"line {number}: write one sentence per line")
        for m in REFERENCE.finditer(line):
            if m.group(1) != owner:
                errors.append(f"line {number}: reference outside owner {owner}: {m.group(0)}")
    return errors


def check(kind, action, flags, cwd):
    # The session cwd is not where a `cd dir && gh ...` command runs, so its origin cannot name the target owner.
    repo = flags.get("repo")
    if repo is None:
        return ["pass --repo owner/repo so the target owner is explicit"]
    errors = []
    if action == "create":
        if flags["fill"] or "title" not in flags:
            return ["pass --title and --body-file explicitly instead of --fill"]
        if kind == "pr" and not flags["draft"]:
            errors.append("create pull requests as Draft (--draft)")
    # Only PR titles become squash commits read by release-please; issue titles have no consumer of the type.
    if kind == "pr" and "title" in flags:
        if not TITLE_TYPE.match(flags["title"]):
            errors.append(f"title needs a Conventional Commits type: {flags['title']!r}")
        if CJK.search(flags["title"]):
            errors.append("write the title in English")
    if "body_file" in flags:
        try:
            body = open(flags["body_file"] if flags["body_file"].startswith("/") else f"{cwd}/{flags['body_file']}").read()
        except OSError as e:
            return errors + [f"cannot read --body-file: {e}"]
    elif "body" in flags:
        if "$(" in flags["body"] or "`" in flags["body"]:
            return errors + ["write the body to a file and pass --body-file so it can be checked"]
        body = flags["body"]
    else:
        return errors
    errors += body_errors(body, repo.split("/")[0])
    if action == "create":
        source, candidates = templates(kind, repo)
        results = [template_errors(body, t) for t in candidates]
        if results and all(results):
            best = min(results, key=len)
            errors += [f"{e} (template: {source})" for e in best]
    return errors


def print_template(args):
    kind = args[0] if args and args[0] in ("pr", "issue") else None
    if kind is None:
        print("usage: gh-guard.py template pr|issue [--repo owner/repo]", file=sys.stderr)
        return 2
    repo = parse_flags(args[1:]).get("repo") or origin_repo(".")
    source, texts = templates(kind, repo) if repo else (None, [])
    if not texts:
        print(f"no {kind} template found for {repo}", file=sys.stderr)
        return 1
    print(f"# source: {source}\n" + "\n# ---\n".join(texts), end="")
    return 0


def tool_call(event):
    if "toolCall" in event:
        call = event["toolCall"]
        if call.get("name") != "run_command":
            return None
        args = call.get("args", {})
        return args.get("CommandLine", ""), args.get("Cwd") or event.get("cwd", ".")
    if event.get("tool_name") != "Bash":
        return None
    return event.get("tool_input", {}).get("command", ""), event.get("cwd", ".")


def command_errors(command, cwd):
    if not re.search(r"\bgh\s+(pr|issue)\s+(create|comment|edit)\b", command):
        return []
    try:
        invocations = list(gh_invocations(command))
    except ValueError:
        # shlex rejects heredoc prose such as "it's", so only a gh call in command position is treated as unverifiable.
        if COMMAND_POSITION_GH.search(command):
            return ["could not parse this gh command; pass --title as a literal and the body via --body-file"]
        return []
    errors = []
    for kind, action, args in invocations:
        errors += check(kind, action, parse_flags(args), cwd)
    return errors


def main():
    if sys.argv[1:2] == ["template"]:
        return print_template(sys.argv[2:])
    event = json.load(sys.stdin)
    call = tool_call(event)
    errors = command_errors(*call) if call else []
    message = "\n".join(f"gh-guard: {e}" for e in errors)
    if "toolCall" in event:
        # Antigravity CLI treats a non-zero exit as a hook failure and runs the tool anyway.
        print(json.dumps({"decision": "deny", "reason": message} if errors else {}))
        return 0
    if errors:
        print(message, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
