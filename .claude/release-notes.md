# Release workflow

The target is `bitanon/openzl`. Confirm the remote and default branch
before cutting a release. The repository guard in `.github/workflows/release.yml`
and the pubspec repository URL must match the actual project.

Pub.dev requires a manual first publication. Once the package exists,
enable GitHub Actions in its Admin tab for this repository with tag pattern
`v{{version}}`. See [automated publishing](https://dart.dev/tools/pub/automated-publishing).
Restrict who may push release tags.

The version tag must point to a commit on the default branch. Run
`bash .github/release-notes.sh vX.Y.Z` to validate the tag against
`pubspec.yaml` and the first version heading in `CHANGELOG.md` and preview
the release body. Both `# X.Y.Z` and `## X.Y.Z` headings work.

Every release runs the full test matrix, beta, pana and a package dry run.
An already published version skips the upload and proceeds to the GitHub
Release. Otherwise the Dart publishing workflow uses OIDC. A failed
publication blocks the GitHub Release. For a failed run, fix external
configuration as needed and rerun the existing workflow without moving the tag.

The current runtime dependencies are `hashlib` and `zstd_neo`. No downstream
release coordinated with this repository is configured. Review the
published archive for accidental inclusion of native tools, agent links
and local build output during a release dry run.
