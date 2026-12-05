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
