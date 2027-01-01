"""Read the version to release, and its notes, from the top of CHANGELOG.md.

    python3 .github/release_notes.py version [CHANGELOG]   prints it, or nothing
    python3 .github/release_notes.py notes [CHANGELOG]     prints the release notes

The top entry is a release when it has a date: `## 1.0.2 (2027-01-15)`.
See docs/releasing.md.
"""
import re
import sys
from pathlib import Path

REPO = "https://github.com/conorbronsdon/agent-memory-kit"
HEADING = re.compile(r"^## (\S+)(?: \((\d{4}-\d{2}-\d{2})\))?[ \t]*$", re.M)
STEPS = """\
### Already using the kit?

In your copy of the kit:

```bash
git fetch --tags
git checkout v{version}
./init.sh --upgrade --path ~/my-context
```

That updates the kit's own files and keeps any you edited.

### New install

You need Git with a name and email set. On Windows, use Git Bash or WSL.

```bash
git clone --branch v{version} {repo}.git
cd agent-memory-kit
./init.sh --path ~/my-context
```
"""


def read(text):
    """Return (version, notes), or ("", reason) when the top entry is not a release."""
    headings = list(HEADING.finditer(text))
    if not headings:
        return "", "the changelog has no entries"
    top = headings[0]
    version = top[1]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        return "", f"{version} is not a version"
    if not top[2]:
        return "", f"{version} has no date"
    entry = text[top.end():headings[1].start() if len(headings) > 1 else len(text)].strip()
    if not entry:
        return "", f"{version} has no notes"
    notes = entry + "\n\n" + STEPS.format(version=version, repo=REPO)
    # An entry without a date was never released, so it has no tag.
    previous = next((h[1] for h in headings[1:] if h[2]), None)
    if previous:
        notes += f"\n**Full changes:** {REPO}/compare/v{previous}...v{version}\n"
    return version, notes


def main(argv):
    if len(argv) not in (1, 2) or argv[0] not in ("version", "notes"):
        print(__doc__, file=sys.stderr)
        return 2
    path = Path(argv[1]) if len(argv) == 2 else Path(__file__).resolve().parents[1] / "CHANGELOG.md"
    version, detail = read(path.read_text(encoding="utf-8"))
    if not version:
        print(f"no release: {detail}", file=sys.stderr)
        return 1 if argv[0] == "notes" else 0
    out = detail if argv[0] == "notes" else version + "\n"
    sys.stdout.buffer.write(out.encode("utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
