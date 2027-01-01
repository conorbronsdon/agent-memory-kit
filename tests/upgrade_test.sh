#!/usr/bin/env sh
# init.sh --upgrade replaces unedited kit files and never touches user files.
# tests/fixtures/old-install holds kit files as shipped in November 2026, before
# .agent-memory-kit/ existed. CI checkouts have no history to read them from.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OLD="$ROOT/tests/fixtures/old-install"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/memory-upgrade.XXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export HOME="$tmp/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir "$HOME"
fail() { echo "not ok - $*" >&2; [ ! -f "$tmp/out" ] || cat "$tmp/out" >&2; exit 1; }
upgrade() { sh "$ROOT/init.sh" --upgrade "$@" >"$tmp/out" 2>&1; }
says() { grep -qF -- "$1" "$tmp/out" || fail "output lacks: $1"; }
same() { cmp -s "$1" "$2" || fail "$1 differs from $2"; }
# Names, contents, modes and times of everything outside the kit's own files.
user_files() {
  (cd "$1" && find . \( -path ./.claude -o -path ./prompts -o -path ./.agent-memory-kit \) -prune -o -type f -print |
    LC_ALL=C sort | while IFS= read -r f; do ls -ln "$f"; cksum < "$f"; done)
}
all_files() { (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do ls -ln "$f"; cksum < "$f"; done); }

old_install() { # context directory, commands directory
  mkdir -p "$1/prompts" "$1/state" "$1/sessions" "$1/memory/archive" "$2"
  cp "$OLD"/commands/*.md "$2/"
  cp "$OLD/prompts/rot.md" "$1/prompts/"
  printf 'My own context, no final newline' > "$1/CONTEXT.md"
  printf '# Current\r\nwindows line\r\n' > "$1/state/current.md"
  echo '# Decisions' > "$1/state/decisions.md"
  echo '# Log' > "$1/sessions/2026-11-20.md"
  echo '- [Note](project_note.md) - mine' > "$1/memory/MEMORY.md"
  echo 'my note' > "$1/memory/project_note.md"
  echo 'retired' > "$1/memory/archive/old.md"
  echo '| 2026-11-01 | row |' > "$1/memory/ARCHIVE.md"
  # cd, because Git Bash does not convert a path with an apostrophe for git -C.
  (
    cd "$1/memory"
    git init -q
    git add -A
    git -c user.name=T -c user.email=t@example.invalid commit -qm notes
  )
  echo 'uncommitted line' >> "$1/memory/project_note.md"
}

ctx="$tmp/my context's repo"
old_install "$ctx" "$ctx/.claude/commands"
echo 'my own command' > "$ctx/.claude/commands/mine.md"
echo 'my own curator' > "$ctx/prompts/pattern.md"
echo 'my extra rule' >> "$ctx/prompts/rot.md"
cp "$ctx/prompts/rot.md" "$tmp/edited-rot"
# An untouched file from a Windows clone has CRLF line endings.
awk '{printf "%s\r\n", $0}' "$OLD/commands/start.md" > "$ctx/.claude/commands/start.md"
user_files "$ctx" > "$tmp/before"
upgrade --path "$ctx" || fail "upgrade failed"
user_files "$ctx" > "$tmp/after"
same "$tmp/before" "$tmp/after"
for c in start end update dream dream-apply; do same "$ctx/.claude/commands/$c.md" "$ROOT/commands/$c.md"; done
same "$ctx/prompts/lint.md" "$ROOT/prompts/lint.md"
for f in docs/memory-format.md docs/curation.md check-memory.sh check-proposals.py; do
  same "$ctx/.agent-memory-kit/${f##*/}" "$ROOT/$f"
done
test "$(cat "$ctx/.claude/commands/mine.md" "$ctx/prompts/pattern.md")" = "my own command
my own curator" || fail "a user's own command or curator changed"
says "updated: .claude/commands/start.md"
says "added: .claude/commands/end.md"
echo "ok - old install upgraded, user files untouched"

same "$ctx/prompts/rot.md" "$tmp/edited-rot"
says "KEPT (not a version the kit shipped): prompts/rot.md"
# The printed command must survive the space and the apostrophe in the path.
command=$(grep '^    diff ' "$tmp/out")
sh -c "$command" > "$tmp/diff" || test "$?" -eq 1 || fail "printed diff command does not run"
grep -q '^< my extra rule' "$tmp/diff" || fail "printed diff command does not show the edit"
echo "ok - edited kit file is kept and explained"

all_files "$ctx" > "$tmp/before"
upgrade --path "$ctx" || fail "second upgrade failed"
all_files "$ctx" > "$tmp/after"
same "$tmp/before" "$tmp/after"
if grep -Eq '^  (updated|added):' "$tmp/out"; then fail "second upgrade changed something"; fi
rm "$ctx/prompts/rot.md"
upgrade --path "$ctx"
same "$ctx/prompts/rot.md" "$ROOT/prompts/rot.md"
echo "ok - second run changes nothing, and deleting an edited file accepts the new one"

echo 'dotfiles' > "$tmp/dotfile"
rm "$ctx/.claude/commands/end.md"
# Git Bash's ln -s makes a copy unless told otherwise. Other systems ignore MSYS.
MSYS="${MSYS:-} winsymlinks:sys" ln -s "$tmp/dotfile" "$ctx/.claude/commands/end.md"
upgrade --path "$ctx"
test "$(cat "$tmp/dotfile")" = dotfiles || fail "upgrade wrote through a link"
test -L "$ctx/.claude/commands/end.md" || fail "upgrade replaced a link"
echo "ok - linked files are left alone"

old_install "$tmp/global" "$HOME/.claude/commands"
cp "$ROOT/commands/dream-apply.md" "$HOME/.claude/commands/"
upgrade --path "$tmp/global"
same "$HOME/.claude/commands/start.md" "$ROOT/commands/start.md"
test ! -e "$tmp/global/.claude" || fail "global install gained local commands"
cp "$OLD/commands/start.md" "$HOME/.claude/commands/start.md"
upgrade --path "$ctx"
same "$HOME/.claude/commands/start.md" "$OLD/commands/start.md"
says "Add --commands global"
echo "ok - global commands are found, and only mentioned when local ones exist"

mkdir "$tmp/empty"
if upgrade --path "$tmp/empty"; then fail "upgraded a directory with no install"; fi
if upgrade --path "$tmp/missing"; then fail "upgraded a missing directory"; fi
if upgrade --path "$ROOT"; then fail "upgraded the kit itself"; fi
if upgrade --path "$ctx" --force; then fail "accepted --force"; fi
if upgrade --path "$ctx" --memory-dir "$tmp/m"; then fail "accepted --memory-dir"; fi
test -z "$(ls -A "$tmp/empty")" && test ! -e "$tmp/missing" && test ! -e "$tmp/m" || fail "a refused upgrade wrote files"
echo "ok - refused upgrades write nothing"

status=0
for f in commands/start.md commands/end.md commands/update.md commands/dream.md commands/dream-apply.md \
  prompts/rot.md prompts/lint.md docs/memory-format.md docs/curation.md check-memory.sh check-proposals.py; do
  line="$(tr -d '\r' < "$ROOT/$f" | (cd / && git hash-object --stdin)) $f"
  if ! grep -qxF "$line" "$ROOT/kit-versions.txt"; then
    echo "Add this line to kit-versions.txt: $line" >&2
    status=1
  fi
done
[ "$status" -eq 0 ] || fail "kit-versions.txt is missing a current version"
echo "ok - kit-versions.txt lists every current kit file"
