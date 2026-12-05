#!/usr/bin/env python3
import json
import os
import sys

stub_dir = os.environ["STUB_DIR"]
args = sys.argv[1:]
with open(os.path.join(stub_dir, "calls"), "a") as f:
    f.write(json.dumps(args) + "\n")


def read(name, default=""):
    path = os.path.join(stub_dir, name)
    return open(path).read() if os.path.exists(path) else default


fields = dict(a.split("=", 1) for a in args if "=" in a and not a.startswith("query="))
if args[:2] == ["api", "graphql"] and "id" in fields:
    if fields["id"] in read("fail_ids").split():
        print("GraphQL: boom", file=sys.stderr)
        sys.exit(1)
    with open(os.path.join(stub_dir, "minimized"), "a") as f:
        f.write(fields["id"] + "\n")
    print('{"data":{"minimizeComment":{"minimizedComment":{"isMinimized":true}}}}')
elif args[:2] == ["api", "graphql"]:
    if os.environ.get("STUB_QUERY_FAIL"):
        print("HTTP 502", file=sys.stderr)
        sys.exit(1)
    minimized = read("minimized").split()
    pages = json.loads(read("pages.json"))
    for page in pages:
        for node in page["data"]["repository"]["issue"]["comments"]["nodes"]:
            node["isMinimized"] = node["isMinimized"] or node["id"] in minimized
    print(json.dumps(pages))
elif args[0] == "api" and "/issues/comments/" in args[1]:
    if os.environ.get("STUB_REST_FAIL"):
        print("HTTP 404", file=sys.stderr)
        sys.exit(1)
    sys.stdout.write(read("comment.json"))
else:
    print(f"gh stub: unexpected call {args}", file=sys.stderr)
    sys.exit(99)
