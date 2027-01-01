# Changelog

Merging a new dated entry at the top of this file releases that version. See
[docs/releasing.md](docs/releasing.md).

## 1.0.1 (2027-01-01)

A bug-fix release for Windows.

### Fixed

- On Windows, `/end`, `/dream` and `/dream-apply` can now save when the path to your memory folder contains an apostrophe (#51).
- The Git commands `init.sh` prints for you to run now work with those paths too.
- `init.sh` handles a context folder inside another Git repo correctly when it adds `memory/` to `.gitignore` (#54).

### For maintainers

- `tests/curator_behaviour.py` is a repeatable test of how the two curators behave with a model you choose. It has not been run against a model yet (#49).

## 1.0.0 (2026-12-31)

The first tagged release. [Release notes](https://github.com/conorbronsdon/agent-memory-kit/releases/tag/v1.0.0)
