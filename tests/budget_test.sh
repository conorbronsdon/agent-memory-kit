#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/memory-budget.XXXXXX")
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
unset AGENT_MEMORY_DIR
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
echo "ok - byte and line limits, directory priority and content-free reporting"
