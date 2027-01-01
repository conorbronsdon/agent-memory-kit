# Releasing

Merge a pull request that adds a dated entry at the top of the
[changelog](../CHANGELOG.md), such as `## 1.0.2 (2027-01-15)`. **Merging it is
the decision to release.** Nothing asks again.

The [release workflow](../.github/workflows/release.yml) then runs the tests on
that commit, tags it and creates the GitHub release. The release notes are the
changelog entry, followed by the upgrade and install steps.

- To merge an entry without releasing it, leave out the date.
- If a run fails by chance, rerun its failed jobs. If it needs a fix, merge the
  fix, then run `gh workflow run release.yml`. A version that is already
  released is skipped.

There is no npm or PyPI package. Packages with this name on those sites belong
to other projects.
