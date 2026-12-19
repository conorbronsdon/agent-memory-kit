#!/usr/bin/env sh
# Count the memory index without printing any memory text. Run in the context root.
set -eu

case "$#" in
  0)
    if [ -n "${AGENT_MEMORY_DIR:-}" ]; then
      dir=$AGENT_MEMORY_DIR
    elif [ -d ./memory ]; then
      dir=./memory
    else
      # Claude Code names the store after the working directory, with every
      # character other than an ASCII letter or digit replaced by '-'. The
      # letters are listed, not ranged, so the locale cannot widen the set.
      # Git Bash/MSYS pwd prints /c/..., but Claude Code encodes C:\...;
      # pwd -W gives the Windows form there and fails harmlessly elsewhere.
      encoded=$({ pwd -W 2>/dev/null || pwd; } | sed 's/[^ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789]/-/g')
      dir="$HOME/.claude/projects/$encoded/memory"
    fi ;;
  1) dir=${1:?memory directory cannot be empty} ;;
  *) echo "usage: sh check-memory.sh [memory-directory]" >&2; exit 2 ;;
esac

index=$dir/MEMORY.md
if [ ! -f "$index" ] || [ ! -r "$index" ]; then
  echo "Cannot read $index" >&2
  exit 2
fi

# Count actual bytes including CRLF. wc distinguishes a final unterminated line.
export LC_ALL=C
total=$(wc -c < "$index") || exit 2
awk -v total="$total" '
  {
    size += length($0) + 1
    if (!cut && (NR > 200 || (size > 25000 && total > 25000))) {
      cut = NR
      reason = (NR > 200 ? "200 lines" : "25000 bytes")
    }
  }
  END {
    printf "MEMORY.md: %d line%s, %d byte%s\n", NR, (NR == 1 ? "" : "s"), total, (total == 1 ? "" : "s")
    if (cut) {
      printf "OVER: first affected line %d (limit %s)\n", cut, reason
      exit 1
    }
    if (NR > 100) print "ADVISORY: above the kit target of 100 lines"
    else print "OK: within the kit target"
  }
' < "$index"
