SHELL := /bin/bash
TESTS = $(shell git ls-files -- '*.test.sh' '*.test.py' ':!:eval/**')
SCRIPTS = $(shell git ls-files -- '.claude/**.sh' '.githooks/**' ':!:eval/**' | xargs grep -l '^\#!/usr/bin/env bash' 2>/dev/null)

.PHONY: check test lint

check: lint test

test:
	@status=0; for t in $(TESTS); do echo "== $$t"; "./$$t" || status=1; done; exit $$status

lint:
	shellcheck $(SCRIPTS)
	perl -c .claude/skills/delegated-development/bound.pl
	@# core.filemode=false in .gitconfig makes git record new scripts without the executable bit.
	@bad=$$(git ls-files -s -- .claude .githooks tests eval | awk '$$1=="100644" {print $$4}' | while read -r f; do head -c2 "$$f" | grep -q '#!' && echo "$$f"; done); \
	[ -z "$$bad" ] || { printf 'tracked without the executable bit (git update-index --chmod=+x):\n%s\n' "$$bad"; exit 1; }
