#!/usr/bin/env sh
# init.sh - scaffold a context repo wired for agent-memory-kit.
#
# Installs the slash commands, the curator prompts, a starter context tree,
# and git-inits the memory dir (the load-bearing step you don't want to forget).
# A memory dir inside the context is added to the context's .gitignore.
# Idempotent: existing files are left alone unless you pass --force.
#
# Usage:
#   ./init.sh [--path DIR] [--memory-dir DIR] [--commands global|local]
#             [--force] [--help]
#   ./init.sh --upgrade [--path DIR] [--commands global|local]
#
#   --path DIR         Where to scaffold the context (default: current dir).
#   --memory-dir DIR   Where the memory repo lives (default: <path>/memory).
#                      A relative DIR resolves against the current dir.
#                      Point this at Claude Code's per-project store if you
#                      prefer that over an in-repo memory dir.
#   --commands local   Install commands to <path>/.claude/commands (default).
#   --commands global  Install commands to ~/.claude/commands instead.
#   --upgrade          Update an existing install: replace only the kit's own
#                      files. Files you edited are kept and listed. Never
#                      touches CONTEXT.md, state/, sessions/ or your memory.
#   --force            WARNING: overwrites YOUR files too: CONTEXT.md,
#                      state/current.md, MEMORY.md and ARCHIVE.md, plus any
#                      edits to the kit's files. Use --upgrade to update.
#
# POSIX sh. Works on macOS, Linux, and Git Bash on Windows.

set -eu

# --- resolve the kit's own location, so copies work from anywhere ----------
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# --- defaults --------------------------------------------------------------
TARGET="."
MEMORY_DIR=""
COMMANDS_SCOPE=""
FORCE=0
UPGRADE=0

# The kit's own files. Everything else in an install belongs to the user.
KIT_COMMANDS="commands/start.md commands/end.md commands/update.md commands/dream.md commands/dream-apply.md"
KIT_PROMPTS="prompts/rot.md prompts/lint.md"
KIT_SUPPORT="docs/memory-format.md docs/curation.md check-memory.sh check-proposals.py"

# --- args ------------------------------------------------------------------
while [ $# -gt 0 ]; do
  case "$1" in
    --path|--memory-dir|--commands)
      if [ "$#" -lt 2 ] || [ -z "$2" ] || [ "${2#--}" != "$2" ]; then
        echo "init.sh: $1 requires a value" >&2
        exit 2
      fi ;;
  esac
  case "$1" in
    --path)        TARGET="$2"; shift 2 ;;
    --memory-dir)  MEMORY_DIR="$2"; shift 2 ;;
    --commands)    COMMANDS_SCOPE="$2"; shift 2 ;;
    --force)       FORCE=1; shift ;;
    --upgrade)     UPGRADE=1; shift ;;
    --help|-h)
      sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *)
      echo "init.sh: unknown argument '$1' (try --help)" >&2
      exit 2 ;;
  esac
done

case "$COMMANDS_SCOPE" in
  ""|local|global) ;;
  *) echo "init.sh: --commands must be local or global" >&2; exit 2 ;;
esac

# --- helper: where a kit file is installed ---------------------------------
installed_path() {
  case "$1" in
    commands/*) printf '%s\n' "$CMD_DIR/${1#commands/}" ;;
    prompts/*)  printf '%s\n' "$TARGET/$1" ;;
    *)          printf '%s\n' "$TARGET/.agent-memory-kit/${1##*/}" ;;
  esac
}

# A directory as Git for Windows can open it. Git Bash does not convert /c/...
# arguments that contain an apostrophe or a bracket.
native_path() { (CDPATH= cd -- "$1" && { pwd -W 2>/dev/null || pwd; }); }

shell_quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# Git blob id, ignoring CRLF, computed outside any repository's settings.
fingerprint() { tr -d '\r' < "$1" | (cd / && env -u GIT_DIR git hash-object --stdin); }

# --- upgrade: replace unedited kit files, touch nothing else ---------------
upgrade_file() {
  src="$SCRIPT_DIR/$1"
  dst=$(installed_path "$1")
  shown=${dst#"$TARGET"/}
  if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
    what=added
  elif [ -L "$dst" ] || [ ! -f "$dst" ] || [ ! -r "$dst" ]; then
    what=kept
  else
    id=$(fingerprint "$dst")
    if [ "$id" = "$(fingerprint "$src")" ]; then
      echo "  up to date: $shown"
      return 0
    elif grep -qxF "$id $1" "$SCRIPT_DIR/kit-versions.txt"; then
      what=updated
    else
      what=kept
    fi
  fi
  if [ "$what" = kept ]; then
    echo "  KEPT (not a version the kit shipped): $shown"
    kept_help="$kept_help
    diff $(shell_quote "$dst") $(shell_quote "$src")"
    return 0
  fi
  mkdir -p "$(dirname -- "$dst")"
  # Write beside the target, then rename, so an interruption leaves it whole.
  partial="$dst.kit-upgrade.$$"
  cp "$src" "$partial"
  mv -f "$partial" "$dst"
  partial=""
  echo "  $what: $shown"
}

if [ "$UPGRADE" -eq 1 ]; then
  if [ "$FORCE" -eq 1 ] || [ -n "$MEMORY_DIR" ]; then
    echo "init.sh: --upgrade cannot be combined with --force or --memory-dir" >&2
    exit 2
  fi
  if [ ! -d "$TARGET/.agent-memory-kit" ] && [ ! -f "$TARGET/prompts/rot.md" ]; then
    echo "init.sh: no agent-memory-kit install found in $TARGET (set --path)" >&2
    exit 1
  fi
  TARGET=$(CDPATH= cd -- "$TARGET" && pwd)
  if [ "$(cd "$TARGET" && pwd -P)" = "$(cd "$SCRIPT_DIR" && pwd -P)" ]; then
    echo "init.sh: that is the kit itself. Pass --path with your context directory." >&2
    exit 1
  fi
  for f in $KIT_COMMANDS $KIT_PROMPTS $KIT_SUPPORT kit-versions.txt; do
    if [ ! -r "$SCRIPT_DIR/$f" ]; then
      echo "init.sh: this copy of the kit is missing $f. Nothing was changed." >&2
      exit 1
    fi
  done
  if [ -z "$(fingerprint "$SCRIPT_DIR/kit-versions.txt")" ]; then
    echo "init.sh: git could not read the kit's files. Nothing was changed." >&2
    exit 1
  fi
  CMD_DIR="$TARGET/.claude/commands"
  global_dir="$HOME/.claude/commands"
  if [ "$COMMANDS_SCOPE" = global ]; then
    CMD_DIR=$global_dir
  elif [ -z "$COMMANDS_SCOPE" ] && [ -f "$global_dir/dream.md" ] && [ -f "$global_dir/dream-apply.md" ]; then
    if [ -f "$CMD_DIR/dream.md" ]; then
      also_global=1
    else
      CMD_DIR=$global_dir
    fi
  fi
  kept_help=""
  partial=""
  trap '[ -z "$partial" ] || rm -f "$partial"' EXIT
  trap 'exit 1' HUP INT TERM
  echo "agent-memory-kit: upgrading $TARGET"
  for f in $KIT_COMMANDS $KIT_PROMPTS $KIT_SUPPORT; do upgrade_file "$f"; done
  echo "  not touched: CONTEXT.md, state/, sessions/, your memory notes and index"
  if [ "${also_global:-0}" -eq 1 ]; then
    echo "  not touched: $global_dir also has kit commands. Add --commands global to update those."
  fi
  if [ -n "$kept_help" ]; then
    echo
    echo "The KEPT files look edited, so your versions are still in place. The updated"
    echo "files may rely on changes they lack. Compare each one (< yours, > the kit's):"
    printf '%s\n' "${kept_help#?}"
    echo "Then copy the lines you want into your file. To drop your edits instead, delete"
    echo "your file and run --upgrade again."
  fi
  echo
  echo "Upgrade finished. Running it again is safe."
  exit 0
fi

mkdir -p "$TARGET"
TARGET=$(CDPATH= cd -- "$TARGET" && pwd)
[ -n "$MEMORY_DIR" ] || MEMORY_DIR="$TARGET/memory"
# Resolve to an absolute path (relative to where init.sh was run, like --path).
# The printed `export AGENT_MEMORY_DIR=...` is read from the agent's cwd, so a
# relative value would point somewhere else entirely.
mkdir -p "$MEMORY_DIR"
MEMORY_DIR=$(CDPATH= cd -- "$MEMORY_DIR" && pwd)

echo "agent-memory-kit: scaffolding into $TARGET"

# --- helper: copy a file only if missing (or --force) ----------------------
place() {
  src="$1"; dst="$2"
  if [ -e "$dst" ] && [ "$FORCE" -eq 0 ]; then
    echo "  skip (exists): ${dst#$TARGET/}"
  else
    mkdir -p "$(dirname -- "$dst")"
    cp "$src" "$dst"
    echo "  wrote: ${dst#$TARGET/}"
  fi
}

# --- 1. context scaffold ---------------------------------------------------
place "$SCRIPT_DIR/context-starter/CONTEXT.md"       "$TARGET/CONTEXT.md"
place "$SCRIPT_DIR/context-starter/state/current.md" "$TARGET/state/current.md"
mkdir -p "$TARGET/sessions"
[ -e "$TARGET/sessions/.gitkeep" ] || : > "$TARGET/sessions/.gitkeep"

# --- 2. commands -----------------------------------------------------------
if [ "$COMMANDS_SCOPE" = "global" ]; then
  CMD_DIR="$HOME/.claude/commands"
else
  CMD_DIR="$TARGET/.claude/commands"
fi
mkdir -p "$CMD_DIR"
for f in $KIT_COMMANDS; do place "$SCRIPT_DIR/$f" "$(installed_path "$f")"; done
echo "  commands installed to: $CMD_DIR"

# --- 3. curator prompts (read by /dream relative to cwd) -------------------
for f in $KIT_PROMPTS; do place "$SCRIPT_DIR/$f" "$(installed_path "$f")"; done

# Keep command references and the read-only checker beside the context.
for f in $KIT_SUPPORT; do place "$SCRIPT_DIR/$f" "$(installed_path "$f")"; done

# --- 4. memory dir: scaffold + git init (local-only) -----------------------
mkdir -p "$MEMORY_DIR"
place "$SCRIPT_DIR/context-starter/memory/MEMORY.md" "$MEMORY_DIR/MEMORY.md"

# ARCHIVE.md is generated, not copied, so it can't go through place(). Mirror
# place()'s idempotency: skip if it exists (unless --force), and always print.
ARCHIVE_DST="$MEMORY_DIR/ARCHIVE.md"
if [ -e "$ARCHIVE_DST" ] && [ "$FORCE" -eq 0 ]; then
  echo "  skip (exists): ${ARCHIVE_DST#$TARGET/}"
else
  printf '# Archive\n\nTombstone rows for retired memories. The files themselves live in `archive/`,\neach stamped `archived: YYYY-MM-DD`. A row on its own is not an archive — without\nthe stamp and the move, the file stays in the memory root and reads as live.\n\n| date | memory | reason |\n|---|---|---|\n' > "$ARCHIVE_DST"
  echo "  wrote: ${ARCHIVE_DST#$TARGET/}"
fi

# archive/ must exist before the first retirement: `git mv x.md archive/x.md`
# does NOT create it and dies at exit 128 mid-procedure. .gitkeep because git
# does not track empty directories, and the seed commit below would drop it.
mkdir -p "$MEMORY_DIR/archive"
if [ -e "$MEMORY_DIR/archive/.gitkeep" ]; then
  echo "  skip (exists): ${MEMORY_DIR#$TARGET/}/archive/.gitkeep"
else
  : > "$MEMORY_DIR/archive/.gitkeep"
  echo "  wrote: ${MEMORY_DIR#$TARGET/}/archive/.gitkeep"
fi

# Keep the memory repo out of a surrounding context repo. Done before the memory
# repo is created, so a failed seed commit cannot leave it unprotected.
# Otherwise `git add -A` in the context records memory/ as an embedded
# repository: a link to a commit, and an empty folder in every clone. Written
# even when the context is not a Git repo yet, because it may become one.
ignore_memory() {
  case "$MEMORY_DIR" in "$TARGET"/?*) ;; *) return 0 ;; esac
  rel=${MEMORY_DIR#"$TARGET"/}
  # Empty only when the context is the root of its own repo. A repo further up
  # does not count: its files and rules stop applying after a `git init` here.
  prefix=$(cd "$TARGET" && git rev-parse --show-prefix 2>/dev/null) || prefix=none
  if [ -z "$prefix" ] && [ -n "$(cd "$TARGET" && git --literal-pathspecs ls-files -- "$rel" 2>/dev/null)" ]; then
    echo "  NOTE: the context repo already tracks $rel. To stop tracking it and keep" >&2
    echo "        the files: git --literal-pathspecs -C $(shell_quote "$(native_path "$TARGET")") rm -rf --cached -- $(shell_quote "$rel")" >&2
    echo "        then run init.sh again to add it to .gitignore." >&2
    return 0
  fi
  # Trust an existing rule only from the context's own .gitignore. One from
  # .git/info/exclude or your global settings is not shared with other copies.
  if [ -z "$prefix" ] && ( cd "$TARGET" && git check-ignore -q -- "$rel" 2>/dev/null &&
       git check-ignore -v -- "$rel" 2>/dev/null | grep -q '^\.gitignore:' ); then
    echo "  skip (already ignored): $rel/"
    return 0
  fi
  # Escape the characters .gitignore treats as patterns.
  line="/$(printf '%s' "$rel" | sed 's/[][\\*?]/\\&/g')/"
  ignore="$TARGET/.gitignore"
  if [ -L "$ignore" ] || { [ -e "$ignore" ] && { [ ! -f "$ignore" ] || [ ! -w "$ignore" ]; }; }; then
    echo "  NOTE: could not edit .gitignore. Add this line to it yourself: $line" >&2
    return 0
  fi
  if [ -f "$ignore" ] && tr -d '\r' < "$ignore" | grep -qxF -- "$line"; then
    echo "  skip (already ignored): $rel/"
    return 0
  fi
  # A file with no final newline would otherwise run into the new line.
  if [ -s "$ignore" ] && [ -n "$(tail -c 1 "$ignore")" ]; then printf '\n' >> "$ignore"; fi
  printf '%s\n' "$line" >> "$ignore"
  echo "  wrote: .gitignore (ignores $line)"
}
ignore_memory

memory_repo_prefix() {
  ( cd "$MEMORY_DIR" && git rev-parse --show-prefix 2>/dev/null ) || return 1
}

REPO_PREFIX=$(memory_repo_prefix || printf '__not_a_repo__')
if [ -z "$REPO_PREFIX" ]; then
  if ( cd "$MEMORY_DIR" && git rev-parse --verify HEAD >/dev/null 2>&1 ); then
    echo "  memory git: already a repo (left alone)"
  else
    echo "init.sh: memory git repository exists but has no seed commit" >&2
    echo "         Review its staged files and create the initial commit manually." >&2
    exit 1
  fi
else
  # A surrounding context repository does not make memory/ its own repository.
  # Stage only files owned by this installer: pre-existing user files and any
  # unrelated staged paths must never leak into the seed commit.
  if [ -e "$MEMORY_DIR/.git" ] || [ -L "$MEMORY_DIR/.git" ]; then
    echo "init.sh: $MEMORY_DIR/.git exists but is not a usable repository" >&2
    echo "         Fix or remove it, then rerun init.sh." >&2
    exit 1
  fi
  ( cd "$MEMORY_DIR" && git init -q ) || {
    echo "init.sh: could not initialize the memory repository" >&2
    exit 1
  }
  (
    cd "$MEMORY_DIR"
    git add -- MEMORY.md ARCHIVE.md archive/.gitkeep
    git commit -q -m "seed memory" -- MEMORY.md ARCHIVE.md archive/.gitkeep
  ) || {
    echo "init.sh: memory repo was initialized, but the seed commit failed" >&2
    echo "         The repository and staged scaffold were preserved for review." >&2
    echo "         Fix the reported git error and create the seed commit manually." >&2
    exit 1
  }
  echo "  memory git: initialized + seeded (local-only, no remote)"
fi

# guard: memory holds durable, possibly-private facts. Keep it local.
HOOK_DST="$MEMORY_DIR/.git/hooks/pre-push"
if [ -d "$MEMORY_DIR/.git" ]; then
  if [ -e "$HOOK_DST" ] || [ -L "$HOOK_DST" ]; then
    echo "  skip (exists): ${HOOK_DST#$TARGET/}"
  else
    mkdir -p "$MEMORY_DIR/.git/hooks"
    printf '#!/usr/bin/env sh\necho "agent-memory-kit: refusing to push memory repo (keep local-only; bypass with --no-verify)" >&2\nexit 1\n' > "$HOOK_DST"
    chmod +x "$HOOK_DST"
    echo "  wrote: ${HOOK_DST#$TARGET/}"
  fi
fi

if ( cd "$MEMORY_DIR" && git remote 2>/dev/null | grep -q . ); then
  echo "  WARNING: memory repo has a remote configured." >&2
  echo "           If this memory is private, remove it: git -C $(shell_quote "$(native_path "$MEMORY_DIR")") remote remove <name>" >&2
fi

# --- next steps ------------------------------------------------------------
quoted_dir=$(printf '%s' "$MEMORY_DIR" | sed "s/'/'\\\\''/g")
cat <<EOF

Done. Next:
  1. Fill in CONTEXT.md (who you are + routing) and state/current.md.
  2. If memory lives outside this repo, export AGENT_MEMORY_DIR='$quoted_dir'
  3. Open your agent here and run /start. Close with /end. Curate with /dream.

Try it now: run /dream against the seeded memory to see an empty-but-valid pass.

Memory dir: $MEMORY_DIR  (keep it local if it holds anything private)
EOF
