#!/usr/bin/env bash
set -euo pipefail
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/setup.sh"
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.test GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.test
new_case() { CASE="$ROOT/$1"; mkdir -p "$CASE/vault/.obsidian"; git init --bare -q "$CASE/remote.git"; V="$CASE/vault"; R="$CASE/remote.git"; }
run() { bash "$SCRIPT" --vault "$V" --remote "$R" "$@" >"$CASE/log" 2>&1; }
refuse() { if run "$@"; then cat "$CASE/log"; echo 'expected refusal' >&2; exit 1; fi; }
new_case full; echo note >"$V/note.md"; echo private >"$V/.obsidian/config.json"; echo '*.secret' >"$V/.gitignore"; echo secret >"$V/token.secret"
run --all
test "$(git -C "$V" ls-files)" = $'.gitignore\nnote.md'
git -C "$V" cat-file -e HEAD:.gitignore
run --all; test "$(git -C "$V" rev-list --count HEAD)" = 1
new_case staged; git -C "$V" init -q; echo private >"$V/private.md"; git -C "$V" add private.md
BEFORE=$(git -C "$V" write-tree); refuse --all; test "$BEFORE" = "$(git -C "$V" write-tree)"; test ! -e "$V/.gitignore"
new_case history; mkdir "$V/share"; echo private >"$V/private.md"; echo note >"$V/share/n.md"; git -C "$V" init -q; git -C "$V" add .; git -C "$V" commit -qm initial; git -C "$V" rm -q private.md; git -C "$V" commit -qm delete
refuse --include share; test ! -e "$V/.gitignore"; test -z "$(git -C "$V" remote)"
new_case selected; mkdir -p "$V/Research Notes/Week 1"; echo yes >"$V/Research Notes/Week 1/n.md"; echo no >"$V/private.md"; echo '*.secret' >"$V/.gitignore"; echo no >"$V/Research Notes/Week 1/token.secret"
run --include 'Research Notes/Week 1'; test "$(git -C "$V" ls-files)" = $'.gitignore\nResearch Notes/Week 1/n.md'
new_case dry; echo '# keep me' >"$V/.gitignore"; echo note >"$V/n.md"; cp "$V/.gitignore" "$CASE/expected"; run --all --dry-run; cmp "$V/.gitignore" "$CASE/expected"; test ! -e "$V/.git"
new_case origin; git -C "$V" init -q; git -C "$V" remote add origin wrong; refuse --all; test "$(git -C "$V" remote get-url origin)" = wrong; test ! -e "$V/.gitignore"
new_case branch; git -C "$V" init -q -b notes; refuse --all --branch main; test "$(git -C "$V" symbolic-ref --short HEAD)" = notes; test ! -e "$V/.gitignore"
new_case parent; git -C "$CASE" init -q; refuse --all; test ! -e "$V/.gitignore"
new_case escape; mkdir "$V/share"; ln -s "$CASE" "$V/share/escape"; refuse --include share; test ! -e "$V/.gitignore"
new_case empty; refuse --include 'share,'; test ! -e "$V/.gitignore"
new_case reject; printf '#!/bin/sh\nexit 1\n' >"$R/hooks/pre-receive"; chmod +x "$R/hooks/pre-receive"; echo note >"$V/n.md"; refuse --all; git -C "$V" rev-parse HEAD >/dev/null; ! grep -q 'Done!' "$CASE/log"
new_case worktree; git -C "$CASE" init -q -b source; echo base >"$CASE/base"; git -C "$CASE" add base; git -C "$CASE" commit -qm initial
rmdir "$V/.obsidian" "$V"; git -C "$CASE" worktree add -q -b notes "$V"; run --all
[[ -f "$V/.git" ]]; test "$(git -C "$V" symbolic-ref --short HEAD)" = notes
new_case tracked; git -C "$V" init -q; echo private >"$V/.obsidian/config.json"; git -C "$V" add .; git -C "$V" commit -qm private
refuse --all; test ! -e "$V/.gitignore"
new_case dryexisting; git -C "$V" init -q -b notes; echo note >"$V/n.md"; git -C "$V" add .; git -C "$V" commit -qm note
snapshot() { python3 - "$V" <<'PY_SNAPSHOT'
import os,sys,hashlib
for root,dirs,files in os.walk(sys.argv[1]):
 for f in sorted(files):
  p=os.path.join(root,f)
  print(os.path.relpath(p,sys.argv[1]),hashlib.sha256(open(p,'rb').read()).hexdigest())
PY_SNAPSHOT
}
snapshot >"$CASE/before"; run --all --dry-run; snapshot >"$CASE/after"; cmp "$CASE/before" "$CASE/after"
new_case siblings; mkdir -p "$V/a/x" "$V/a/y"; echo x >"$V/a/x/n.md"; echo y >"$V/a/y/n.md"; echo no >"$V/a/no.md"
run --include 'a/x,a/y'; test "$(git -C "$V" ls-files)" = $'.gitignore\na/x/n.md\na/y/n.md'
echo 'Bash sync fixtures passed (16 isolated cases)' 
