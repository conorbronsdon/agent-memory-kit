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
      # UTF-16 code unit other than an ASCII letter or digit replaced by '-'.
      # Working on the UTF-8 bytes keeps the locale out of it: one '-' per
      # character, two for a 4-byte character (a surrogate pair in UTF-16),
      # nothing for continuation bytes. The last byte is the newline pwd adds;
      # any other newline is part of the name.
      # Git Bash/MSYS pwd prints /c/..., but Claude Code encodes C:\...;
      # pwd -W gives the Windows form there and fails harmlessly elsewhere.
      encoded=$({ pwd -W 2>/dev/null || pwd; } | od -An -v -tu1 | LC_ALL=C awk '
        { for (i = 1; i <= NF; i++) byte[++n] = $i + 0 }
        END {
          for (i = 1; i < n; i++) {
            c = byte[i]
            if ((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)) printf "%c", c
            else if (c < 128 || (c >= 192 && c < 240)) printf "-"
            else if (c >= 240) printf "--"
          }
        }')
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
