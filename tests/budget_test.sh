#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
# The expected store names below assume an ASCII parent path.
base=${TMPDIR:-/tmp}
case $base in *[!A-Za-z0-9/._:\\-]*) base=/tmp ;; esac
tmp=$(mktemp -d "$base/memory-budget.XXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
cd "$tmp"
mkdir -p "external store" memory
export AGENT_MEMORY_DIR="$tmp/external store"
file="$AGENT_MEMORY_DIR/MEMORY.md"

check() {
  status=0
  actual=$(sh "$ROOT/check-memory.sh" 2>&1) || status=$?
  if [ "$status" -ne "$1" ] || ! printf '%s' "$actual" | grep -F -q "$2"; then
    echo "expected $1 $2, got $status $actual" >&2
    exit 1
  fi
  case $actual in *sensitive*) exit 1 ;; esac
}

check 2 "Cannot read"
: > "$file"
check 0 "0 lines, 0 bytes"
awk 'BEGIN {for (i=0;i<100;i++) print "sensitive"}' > "$file"
check 0 "OK"
awk 'BEGIN {for (i=0;i<100;i++) print "sensitive"}' >> "$file"
check 0 "ADVISORY"
printf 'sensitive' >> "$file"
check 1 "line 201"
awk 'BEGIN {for (i=0;i<12500;i++) printf "é"}' > "$file"
check 0 "1 line, 25000 bytes"
printf '\n' >> "$file"
check 1 "line 1 (limit 25000 bytes)"
printf 'sensitive\r\n' > "$file"
awk 'BEGIN {for (i=0;i<25000;i++) printf "A"}' >> "$file"
check 1 "line 2 (limit 25000 bytes)"
printf 'local\n' > memory/MEMORY.md
sh "$ROOT/check-memory.sh" memory | grep -q "6 bytes"
unset AGENT_MEMORY_DIR CLAUDE_CONFIG_DIR
check 0 "6 bytes"
mv memory local
HOME="$tmp/home"
export HOME
# A project path with a space, a period and an underscore: Claude Code turns
# each into '-', so the store name must end in the fixed suffix below.
mkdir "My Project.v2_x"
cd "My Project.v2_x"
encoded=$({ pwd -W 2>/dev/null || pwd; } | sed 's/[^ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789]/-/g')
case $encoded in
  *-My-Project-v2-x) ;;
  *) echo "bad store name: $encoded" >&2; exit 1 ;;
esac
case $encoded in *[!A-Za-z0-9-]*) echo "unencoded character: $encoded" >&2; exit 1 ;; esac
# Under Git Bash the store must use the drive-letter form (C--Users-...).
if pwd -W >/dev/null 2>&1; then
  case $encoded in [A-Za-z]--*) ;; *) echo "bad Windows encoding: $encoded" >&2; exit 1 ;; esac
fi
mkdir -p "$HOME/.claude/projects/$encoded/memory"
printf 'automatic\n' > "$HOME/.claude/projects/$encoded/memory/MEMORY.md"
check 0 "10 bytes"

# Claude Code counts UTF-16 code units: one '-' for a 2- or 3-byte UTF-8
# character, two for a 4-byte one. The expected names are written out here so
# this cannot repeat a mistake in the script. $encoded is the parent's name.
unicode_case() {
  (
    cd "$tmp/My Project.v2_x"
    mkdir "$1"
    cd "$1"
    mkdir -p "$HOME/.claude/projects/$encoded-$2/memory"
    printf 'unicode\n' > "$HOME/.claude/projects/$encoded-$2/memory/MEMORY.md"
    check 0 "8 bytes"
    LC_ALL=C
    export LC_ALL
    check 0 "8 bytes"
  )
}
unicode_case "$(printf 'a\303\251b')" a-b            # U+00E9, 2 bytes
# e + U+0301: Claude Code joins the split accent on macOS but not on Linux.
mkdir "$tmp/bin"
real_path=$PATH
fake_os() { printf '#!/bin/sh\necho %s\n' "$1" > "$tmp/bin/uname"; chmod +x "$tmp/bin/uname"; PATH="$tmp/bin:$real_path"; }
fake_os Linux
unicode_case "$(printf 'je\314\201k')" je-k
if perl -MUnicode::Normalize -e 1 2>/dev/null; then
  fake_os Darwin
  unicode_case "$(printf 'le\314\201m')" l-m
fi
PATH=$real_path
unicode_case "$(printf 'c\342\202\254d')" c-d        # U+20AC, 3 bytes
unicode_case "$(printf 'e\360\237\232\200f')" e--f   # U+1F680, 4 bytes
# Windows does not allow a newline in a directory name.
if ! pwd -W >/dev/null 2>&1; then
  nl='
'
  unicode_case "g${nl}h" g-h
  unicode_case "i${nl}" i-
fi

# Claude Code keeps one store per repository. Expected names were read from
# Claude Code 2.1.358 for each of these layouts.
expect_dir() {
  actual=$(cd "$1" && sh "$ROOT/check-memory.sh" --print-dir 2>&1) || true
  if [ "$actual" != "$2" ]; then
    echo "in $1 expected $2, got $actual" >&2
    exit 1
  fi
}
if ! pwd -W >/dev/null 2>&1; then
  physical=$(cd "$tmp" && pwd -P)
  prefix=$(printf '%s' "$physical" | sed 's/[^A-Za-z0-9]/-/g')
  GIT_CONFIG_GLOBAL=/dev/null
  GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM
  git init -q "$tmp/main"
  git -C "$tmp/main" -c user.name=Fixture -c user.email=fixture@example.invalid commit -q --allow-empty -m seed
  mkdir "$tmp/main/sub"
  git -C "$tmp/main" worktree add -q "$tmp/linked"
  git clone -q --bare "$tmp/main" "$tmp/hub.git"
  git -C "$tmp/hub.git" worktree add -q "$tmp/from-bare" 2>/dev/null
  ln -s "$tmp/main" "$tmp/link"
  ln -s "$tmp/main/sub" "$tmp/sublink"
  for store in main hub-git; do mkdir -p "$HOME/.claude/projects/$prefix-$store/memory"; done
  for place in main main/sub linked link/sub sublink; do
    expect_dir "$tmp/$place" "$HOME/.claude/projects/$prefix-main/memory"
  done
  expect_dir "$tmp/from-bare" "$HOME/.claude/projects/$prefix-hub-git/memory"
  mkdir -p "$tmp/config/projects/$prefix-main/memory"
  (
    CLAUDE_CONFIG_DIR="$tmp/config"
    export CLAUDE_CONFIG_DIR
    expect_dir "$tmp/linked" "$tmp/config/projects/$prefix-main/memory"
  )
  long="$tmp/$(awk 'BEGIN {for (i=0;i<200;i++) printf "a"}')"
  mkdir "$long"
  expect_dir "$long" "Project path too long to locate its store. Set AGENT_MEMORY_DIR."
fi
expect_dir "$tmp/external store" "No memory directory at $HOME/.claude/projects/$(cd "$tmp/external store" && { pwd -W 2>/dev/null || pwd -P; } | sed 's/[^A-Za-z0-9]/-/g')/memory"
(
  AGENT_MEMORY_DIR="$tmp/local"
  export AGENT_MEMORY_DIR
  # Git Bash prints C:/..., which Git and Python can open whatever the name holds.
  expect_dir "$tmp/external store" "$(cd "$tmp/local" && { pwd -W 2>/dev/null || pwd; })"
)
echo "ok - byte and line limits, directory priority and content-free reporting"
