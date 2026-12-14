# Release: notes for openzl

Read with the shared `release` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/release/SKILL.md>,
or `../agent-skills/plugins/dart/skills/release/SKILL.md`). These notes win
where the two disagree.

- **Branch:** `main`. **Package:** `openzl`.
- **Repository:** the workflows publish, test coverage and release only in
  `bitanon/openzl`. Check `git remote -v` before the first release.
- **First release:** pub.dev publishes a new package only by hand. The
  maintainer publishes the first version with `dart pub publish`, then
  enables automated publishing on pub.dev (Admin tab: GitHub Actions,
  repository `bitanon/openzl`, tag pattern `v{{version}}`) and pushes its
  tag. The publish job sees the version on pub.dev, skips the upload and
  still creates the GitHub release. Later tags publish from CI.
- **Upstream:** hashlib. After bumping it, add a 📦 **Dependencies**
  bullet, `` Bump `hashlib` to `^A.B.C`. `` `archive` is third party: read
  its CHANGELOG for changes to its Zstandard codec or SDK floor before a
  bump.
- **Version:** before 1.0.0, minor for a breaking change or new API (a frame
  newly rejected, a new graph or option), patch for anything else.
- **CHANGELOG style:** the `commit-and-changelog` skill.
- **Downstream:** none.
- **Archive:** check the file list of `dart pub publish --dry-run`: nothing
  from `build/`, `tool/` or the agent folders ships.
