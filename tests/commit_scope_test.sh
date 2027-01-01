#!/usr/bin/env bash
# Exercise the commands users actually see with unrelated staged changes.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
base=$(mktemp -d)
trap 'rm -rf "$base"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# Resolve the store as the commands do. Its name has a space and an apostrophe.
mkdir "$base/Kit's memory store"
MEMORY_DIR=$(sh "$root/check-memory.sh" --print-dir "$base/Kit's memory store")
git init -q "$MEMORY_DIR"
git -C "$MEMORY_DIR" config user.name "Fixture"
git -C "$MEMORY_DIR" config user.email fixture@example.invalid
TS=2026-01-01T00-00-00Z
mkdir -p "$MEMORY_DIR/.dreams/$TS" "$MEMORY_DIR/archive"
printf 'example\n' > "$MEMORY_DIR/detail.md"
git -C "$MEMORY_DIR" add detail.md
git -C "$MEMORY_DIR" commit -qm seed
printf 'unrelated\n' > "$MEMORY_DIR/unrelated.md"
git -C "$MEMORY_DIR" add unrelated.md
printf 'report\n' > "$MEMORY_DIR/.dreams/$TS/REPORT.md"

# Copy just the fenced commit instructions into a temporary Bash file.
extract() {
  awk '/^## [0-9]+\. Commit / {section=1}
       section && /^```bash$/ {code=1; next}
       code && /^```$/ {exit}
       code {print}' "$root/commands/$1.md" > "$base/commit.sh"
  test -s "$base/commit.sh"
}

for file in inputs.json proposals.json scratch.md; do
  printf '{}\n' > "$MEMORY_DIR/.dreams/$TS/$file"
done
extract dream
source "$base/commit.sh"
test "$(git -C "$MEMORY_DIR" diff --cached --name-only)" = unrelated.md
test "$(git -C "$MEMORY_DIR" show --format= --name-only HEAD)" = "$(printf '%s\n' ".dreams/$TS/"{REPORT.md,inputs.json,proposals.json})"

git -C "$MEMORY_DIR" mv detail.md archive/detail.md
printf '{}\n' > "$MEMORY_DIR/.dreams/$TS/applied.json"
to_stage=("archive/detail.md" ".dreams/$TS/applied.json")
paths=("detail.md" "${to_stage[@]}")
extract dream-apply
source "$base/commit.sh"
test "$(git -C "$MEMORY_DIR" diff --cached --name-only)" = unrelated.md
git -C "$MEMORY_DIR" cat-file -e HEAD:archive/detail.md
git -C "$MEMORY_DIR" cat-file -e "HEAD:.dreams/$TS/applied.json"
if git -C "$MEMORY_DIR" cat-file -e HEAD:detail.md 2>/dev/null; then exit 1; fi
echo "ok - dream and apply commit only the intended paths"

# A note saved by /end is committed, and only in the memory repository.
block() { # command, text that starts the section
  awk -v start="$2" 'index($0, start) {section=1}
       section && /^```bash$/ {code=1; next}
       code && /^```$/ {exit}
       code {print}' "$root/commands/$1.md" > "$base/block.sh"
  test -s "$base/block.sh"
}
printf 'saved\n' > "$MEMORY_DIR/saved.md"
printf 'index\n' > "$MEMORY_DIR/MEMORY.md"
printf 'other\n' > "$MEMORY_DIR/release1.md"
printf 'saved\n' > "$MEMORY_DIR/release[1].md"
paths=(saved.md "release[1].md" MEMORY.md)
block end "Then commit the saved notes"
source "$base/block.sh"
test "$(git -C "$MEMORY_DIR" show --format= --name-only HEAD)" = "$(printf '%s\n' MEMORY.md "release[1].md" saved.md)"
rm "$MEMORY_DIR/release1.md"
test "$(git -C "$MEMORY_DIR" diff --cached --name-only)" = unrelated.md
(
  git init -q "$base/context"
  mkdir "$base/context/memory"
  MEMORY_DIR="$base/context/memory"
  touch "$MEMORY_DIR/saved.md" "$MEMORY_DIR/MEMORY.md"
  if source "$base/block.sh"; then exit 1; fi
  test -z "$(git -C "$base/context" diff --cached --name-only)"
)

# An uncommitted note can be archived, and a revert restores its text.
git -C "$MEMORY_DIR" config status.showUntrackedFiles no
printf 'original\n' > "$MEMORY_DIR/captured.md"
printf 'index\npending line\n' > "$MEMORY_DIR/MEMORY.md"
at_risk=(captured.md saved.md MEMORY.md ARCHIVE.md)
block dream-apply "Before the first accepted edit"
source "$base/block.sh"
test "$(git -C "$MEMORY_DIR" show --format= --name-only HEAD)" = "$(printf '%s\n' MEMORY.md captured.md)"
test "$(git -C "$MEMORY_DIR" diff --cached --name-only)" = unrelated.md
before=$(git -C "$MEMORY_DIR" rev-parse HEAD)
source "$base/block.sh"
test "$(git -C "$MEMORY_DIR" rev-parse HEAD)" = "$before"
printf 'rewritten\n' > "$MEMORY_DIR/captured.md"
git -C "$MEMORY_DIR" mv captured.md archive/captured.md
git -C "$MEMORY_DIR" commit -q --only -m apply -- captured.md archive/captured.md
git -C "$MEMORY_DIR" reset -q -- unrelated.md
git -C "$MEMORY_DIR" revert --no-edit HEAD >/dev/null
test "$(cat "$MEMORY_DIR/captured.md")" = original
echo "ok - saved notes are committed and an apply can always be reverted"

# Exercise the exact session selector, anchored across leap day.
cd "$base"
awk '/^  ```bash$/ {code=1; next}
     code && /^  ```$/ {exit}
     code {print}' "$root/commands/dream.md" > session-window.sh
test -s session-window.sh
TS=2024-03-01T00-00-00Z
test -z "$(source session-window.sh)"
mkdir sessions
touch sessions/{2024-02-16,2024-02-17,2024-02-29,2024-02-30,2024-03-01,2024-03-02,other}.md
source session-window.sh > actual
printf '%s\n' sessions/{2024-02-17,2024-02-29,2024-03-01}.md > expected
diff -u expected actual
echo "ok - exactly fourteen UTC dates, no future, impossible or out-of-window filenames"
