#!/usr/bin/env bash
# Print only the first version's notes. Accept both # and ## version headings.
set -euo pipefail
tag=${1:?Provide a version tag such as v0.1.0}
version=$(awk '/^version:/ { sub(/\r$/, ""); print $2; exit }' pubspec.yaml)
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$ || "$tag" != "v$version" ]]; then
  echo "Expected tag v$version from pubspec.yaml, got $tag" >&2
  exit 1
fi

awk -v version="$version" '
  { sub(/\r$/, "") }
  /^##?[[:space:]]+/ {
    if (!level) {
      if ($2 != version || NF != 2) {
        print "First changelog heading must match " version > "/dev/stderr"
        exit 1
      }
      level = length($1)
      next
    }
    if (length($1) <= level || $2 ~ /^[0-9]+\.[0-9]+\.[0-9]+/) exit
  }
  level && /[^[:space:]]/ { body = 1 }
  body { print }
  END {
    if (!body) {
      print "Missing release notes in CHANGELOG.md" > "/dev/stderr"
      exit 1
    }
  }
' CHANGELOG.md
