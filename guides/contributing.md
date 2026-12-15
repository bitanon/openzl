# Contributing

This guide covers setting up, the checks a change must pass, and the rules
that hold the project together. Bug reports and pull requests are welcome
on [GitHub](https://github.com/bitanon/openzl). Report a security issue
privately, as [SECURITY.md](../SECURITY.md) describes.

## Setup

You need the Dart SDK, 3.0.0 or later, and Node.js to run the web tests.
For the WebAssembly tests you also need Chrome.

```sh
git clone https://github.com/bitanon/openzl.git
cd openzl
dart pub get
dart test -p vm
```

## The checks

CI runs these on every pull request. Run them before you open one:

```sh
dart format .                    # CI checks: --output=none --set-exit-if-changed .
dart analyze --fatal-infos       # any info fails
dart test                        # the VM and Node.js
dart test -P wasm                # WebAssembly on Chrome
cd test_integration && dart pub get && dart run main.dart
dart run tool/check_integration_api.dart
dart run example/openzl_example.dart
```

`sh scripts/coverage.sh` (`scripts\coverage.bat` on Windows) collects
coverage, and `dart run tool/check_coverage.dart` checks that every line of
`lib/` runs. The first run needs `sh scripts/globals.sh` to install the
coverage tools. Every script in `scripts/` has a `.sh` and a `.bat` twin;
change both.

If you change how frames are read or written, also run the check against
Meta's C library, described in [Testing](testing.md#against-the-c-library).

## Priorities

When two goals pull apart, the earlier one wins:

1. **Frames interoperate with Meta OpenZL.** Frames written here decode
   with the C library at the pinned revision, and its frames in the
   supported graphs decode here.
2. **Untrusted frames decode within bounds.** See
   [Architecture](architecture.md#bounded-decoding).
3. **Speed on the Dart VM.** A change that makes the VM faster is welcome
   even if the web gets slower, as long as the web stays correct.

## Rules

- **Expected bytes come from the C library**, never from this package's
  own output. A test that only checks that the encoder and decoder agree
  cannot catch a bug they share.
- **The public API is frozen.** The five exported names, their signatures
  and their behavior change only through a deprecation, a replacement and
  a breaking-change entry, with the maintainer's agreement. Open an issue
  first.
- **Pure Dart, two dependencies.** `hashlib` and `archive` are the only
  runtime dependencies, and `lib/` never imports `dart:io`. The SDK floor
  stays at 3.0.0.
- **The web is first-class.** Keep products below 2^53 and shifted values
  within 32 bits, so dart2js computes the same bytes.
- **Errors say what is wrong, not the data.** Malformed frames throw
  `FormatException`, bad arguments `ArgumentError`, and tests match the
  whole message.
- **Small files, one concern each.** About 150 lines at most, placed by
  concern as [Architecture](architecture.md#layout) shows. Every `if`,
  `else`, `for` and `while` body is a braced block on its own lines.
- **A header on every Dart file** in `lib/`, `test/`, `benchmark/` and
  `tool/`. Files in `example/` have none, because the README shows them
  verbatim.
- **No new `// ignore:` comments.** Fix the lint instead.

## Adding a transform

A new transform touches the format constants, an algorithm, the decoder's
transform chain, possibly the encoder's graph selection, the tests and the
docs. The checklist is in
[`.claude/skills/new-transform/SKILL.md`](https://github.com/bitanon/openzl/blob/main/.claude/skills/new-transform/SKILL.md),
written for coding agents but just as useful to people. Start from the wire
format in Meta's source at the pinned revision, not from another
implementation.

## Performance changes

A change made for speed needs before and after numbers from the same
machine, and proof that the frames and decoded bytes are identical. See
[Benchmarking](benchmarking.md). If the numbers do not show a gain, the
change is not worth its review.

## Docs and README

- The README's Quickstart is `example/openzl_example.dart` verbatim, with
  its output. Change the file, run it, and copy both in.
- The tables between `<!-- file: BENCHMARK.md -->` and
  `<!-- end BENCHMARK.md -->` are generated. Never edit them by hand.
- Keep the counts in "Testing and reliability" in step with the fixtures,
  and "Compatibility and limits" exact.
- Every number in a guide comes from running the code. When behavior
  changes, rerun the snippets and update the numbers.

## CHANGELOG and commits

Unreleased changes go under `# _next_` at the top of
[CHANGELOG.md](../CHANGELOG.md), grouped by kind: breaking changes, new
features, improvements, performance, fixes, documentation and
dependencies. Write for
users: what changed for them, which frames or graphs, and by how much.
Released sections are never edited.

Releases are cut by the maintainer through a tag; CI publishes to pub.dev.
Do not change the version in `pubspec.yaml`.

[All guides](README.md) · Next: [Testing](testing.md)
