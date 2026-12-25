# AGENTS.md

Operating manual for AI coding agents in this repository (applies repo-wide).

`openzl`: a pure Dart encoder and decoder for a subset of Meta's
[OpenZL](https://github.com/meta/openzl) frame format, published to pub.dev
by Sudipto Chandra (`bitanon/openzl`, branch `main`). Priorities, in order:
**frames that interoperate with Meta OpenZL**, **bounded decoding of
untrusted frames**, then **speed on the VM**.

**The VM is the first priority for speed.** A change that makes the VM (AOT
and JIT) faster is wanted even when node (dart2js) or wasm get slower; web
builds must stay correct (node and wasm tests pass), but their speed comes
second.

Dependencies: `hashlib` (XXH3 checksums), a sibling usually at `../hashlib`
(locate it, don't assume), linked through pub.dev, never a path dependency;
and `archive` (the Zstandard transform), a third-party package whose
decoder must run with `throwOnError: true`: without it, corrupt input
decodes to whatever came out instead of throwing. A hashlib
change reaches openzl only after it is published and `hashlib: ^X.Y.Z` is
bumped here. A path `dependency_overrides:` is fine for a local experiment,
never committed.

## Commands

```sh
dart pub get
dart format .                      # CI: --output=none --set-exit-if-changed .
dart analyze --fatal-infos         # CI fails on ANY info
dart test -p vm                    # iterate; add a file or -N "pattern"
dart test -p node
dart test -P wasm                  # dart2wasm on Chrome; run it on its own
cd test_integration && dart pub get && dart run main.dart   # consumer smoke test
dart run tool/check_integration_api.dart  # test_integration uses every API element
sh scripts/coverage.sh             # then: dart run tool/check_coverage.dart
dart run benchmark/openzl.dart --quick --verify  # encode/decode suite (microbench)
dart run example/openzl_example.dart
dart run tool/check_reference.dart build/reference  # against the C library (README)
```

Plain `dart test` runs vm and node. Every `scripts/*.sh` has a `.bat` twin;
change both. First coverage run: `sh scripts/globals.sh`. pana runs only in
CI, on pushes and pull requests to main, not in the release run.

**Skills** (`.claude/skills/<name>/SKILL.md`; other agents: read the file
before the task):

| Skill | Use when |
| --- | --- |
| `preflight` (shared: [`bitanon-dart:preflight`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/preflight/SKILL.md)) | before any commit or "is this ready?": every CI gate, coverage, the reference comparison |
| `bug-fix` (shared: [`bitanon-dart:bug-fix`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/bug-fix/SKILL.md)) | any bug, wrong output or crash: repro, regression test that fails before, root cause, siblings |
| `testing` (shared: [`bitanon-dart:testing`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/testing/SKILL.md)) | writing or fixing tests, every platform, closing coverage; a new transform, a large refactor, an audit or "is this correct?" |
| `security-audit` (shared: [`bitanon-dart:security-audit`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/security-audit/SKILL.md)) | a security review or audit, "is this safe?", or a change to frame parsing, limits or allocation |
| `new-transform` | adding an OpenZL transform, graph or decoding path: every touch point |
| `optimize` (shared: [`bitanon-dart:optimize`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/optimize/SKILL.md)) | before optimizing a hot loop, an allocation or graph selection |
| `benchmark` (shared: [`bitanon-dart:benchmark`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/benchmark/SKILL.md)) | any speed-motivated change: before/after numbers + identical output; adding a benchmark |
| `release` (shared: [`bitanon-dart:release`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/release/SKILL.md)) | version, CHANGELOG, tag, publish |
| `commit-and-changelog` (shared: [`bitanon-dart:commit-and-changelog`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/commit-and-changelog/SKILL.md)) | a change is done: split it into commits, CHANGELOG entry under `# _next_`, propose the titles |
| `integration` (shared: [`bitanon-dart:integration`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/integration/SKILL.md)) | any public API change: call it from `test_integration/`, check API coverage |

Shared skills live in [bitanon/agent-skills](https://github.com/bitanon/agent-skills).
Claude Code loads them as the `bitanon-dart` plugin (enabled in
`.claude/settings.json`; once per clone run
`claude plugin install bitanon-dart@bitanon --scope project`). Codex reads
them through links: with agent-skills checked out at `../agent-skills`, run
`dart run tool/link_skills.dart` (pass the checkout path if it lives
elsewhere) to create the ignored `.agents/skills/` links, then invoke a
skill by name, such as `$preflight`. Other agents read
`plugins/dart/skills/<name>/SKILL.md` there, or in the sibling checkout.
Each shared skill reads this repository's notes in
`.claude/<skill>-notes.md`, such as `.claude/optimize-notes.md`.

## Layout

- `lib/openzl.dart`: only exports, with `show`, the public API: `openzl`
  and `OpenZLCodec` (`src/codec.dart`), `OpenZLGraph` (`src/graph.dart`),
  `OpenZLEncoder` (`src/encoder.dart`: input checks and 1 MiB blocks; it
  writes version 28) and `OpenZLDecoder` (`src/decoder.dart`: limits and
  the block loop; it reads versions 8–28). Every file in `lib/src/` is a
  library of its own; a name not in those `show` lists is internal.
- `lib/src/core/`: `format.dart` (magic, version, `TransformId`),
  `reader.dart` and `writer.dart` (bytes and varints), `limits.dart` (input
  and output limits, the decoder's `WorkBudget`), `converter.dart`
  (`ByteConverter`, the base of both converters, which keeps their common
  supertype and its chunked sink), `checksum.dart` (the low 32 bits of
  XXH3), `parallel.dart` (blocks spread over isolates) and its stand-in
  on the web, `parallel_web.dart`.
- `lib/src/algorithms/`: one file per transform family, both directions:
  `bitpack` (with `unpack` for decoding), `constant`, `delta` (delta and
  ZigZag), `lz4`, `transpose`, `zstd`.
- `lib/src/encoding/`: `header.dart` and `block.dart` (the bytes of the
  frame header and of each block), `plan.dart` (a block's graph and its
  prefix bytes), `select.dart` (graph selection), `numeric.dart` (the
  stride and delta candidates), `fields.dart` (a block split into fields),
  `records.dart` and `layout.dart` (records: their width and fields).
- `lib/src/decoding/`: `header.dart` and `block.dart` (reading the frame
  header and each block), `nodes.dart` (a block's transform table),
  `restore.dart` (the transform chain: stream kinds and element widths),
  `transforms.dart` (each transform's checks, then its algorithm).
- `test/`: `openzl_test.dart` (known answers, round trips, streams),
  `decoder_test.dart` (rejection, truncation, mutation),
  `compare/bitpack_test.dart` (bit packing against the OpenZL spec),
  `benchmark_test.dart` (VM only: the benchmark and README tools),
  `fixtures/openzl_vectors.dart` (frames from the C library); the layout
  is in `.claude/testing-notes.md`. `test_integration/` (a separate
  consumer app that runs every public feature and realistic scenarios, one
  `src/` file per README area; it checks that calls work and agree, not
  vectors, and throws at the end on any failure; a new public symbol gets
  a call there), `benchmark/`, `tool/` (`reference.c`, the C test oracle,
  and `check_reference.dart`, which drives it).
- `example/`: `openzl_example.dart` (the README Quickstart, verbatim) and
  `showcase_example.dart` (the tour in the README picture). `guides/` and
  `screenshots/`: see Docs and screenshots.
- Generated, never edit: `doc/`, `coverage/`, `build/`, `.dart_tool/`.

## Docs and screenshots

- `guides/`: user and contributor guides, beginner to advanced, indexed
  by `guides/README.md` and linked from the README's Guides table. `doc/`
  is only dartdoc output. Every guide ends with an "[All guides](README.md)
  · Next: ..." line in the index's order. A guide's code is run before it
  is written down, and its numbers and outputs are the ones printed.
- `dartdoc_options.yaml` makes three guides the pages of the API's
  categories: Codec and streams (`streams-and-files.md`), Graphs
  (`choosing-a-graph.md`) and Untrusted frames (`untrusted-frames.md`).
  Every public top-level element ends its doc comment with one or more
  `{@category ...}` lines: give a new one the categories it belongs to,
  and update the guide when it changes what the guide says.
- `screenshots/`: the images pub.dev shows (`screenshots:` in
  `pubspec.yaml`), captured from real output with a transparent page, for
  light and dark themes, and cropped at the frame's edge, with no margin
  or shadow outside it: `showcase.png`, the output of
  `example/showcase_example.dart` that the README shows too, and
  `benchmark.png`, BENCHMARK.md's opening "At a glance" section as GitHub
  shows it. Capture them again when that output or BENCHMARK.md changes.
  pana checks them with the WebP tools, which its CI job installs.
- `brand/`: the logo, its small and light-page versions, and `social.png`,
  the preview picture of links to the repository (uploaded by hand in the
  repository settings). `brand/README.md` says which file is for what. The
  README shows `brand/icon.png` by its full URL, since pub.dev needs one,
  and it is the first of the pubspec's `screenshots:`, the thumbnail pub.dev
  shows.

## Hard rules

If a task requires breaking one, the task is wrong: stop and say so.

1. **Interoperate with Meta OpenZL** at the revision pinned in README.md
   and the fixtures. Frames written here decode with the C library, and
   the C library's frames in a supported graph decode here. Expected bytes
   come from the C reference, never from this package's own output.
2. **Decode untrusted frames within bounds.** Check lengths before
   allocating or expanding; keep every intermediate stream within the
   remaining output limit. Reject unsupported or corrupt frames with
   `FormatException` and invalid API arguments with `ArgumentError`.
3. **SDK floor 3.0.0**. The floor also fixes the formatter style. Never
   raise the SDK constraint to make an error go away.
4. **The web is first-class.** On JavaScript, ints are 53-bit doubles and
   bitwise operations are 32-bit: keep products below 2^53 and shifted
   values within 32 bits (the comments in `lz4.dart` and `numeric.dart`
   show how). Wasm ints are 64-bit. Never import `dart:io` in `lib/`.
5. **Runtime dependencies are `hashlib` and `archive` only.** Pure Dart:
   the C program in `tool/` is a development aid, never a dependency.
6. **Everything exported is frozen API.** Changes go through
   `@Deprecated` + replacement + breaking-change CHANGELOG entry +
   maintainer approval. A public class nothing subclasses is `final`.
7. **Never publish.** Never run `dart pub publish` (CI publishes). Pushing
   a `v*` tag releases irreversibly: only via the `release` skill, with the
   maintainer's go-ahead in the current message.
8. **Never `git commit` or `git push` unless the maintainer's current message
   asks for it.** Earlier approvals don't carry over; otherwise leave the work
   in the tree and propose a commit title.

## Conventions

- **Header** on every Dart file in `lib/`, `test/`, `benchmark/` and
  `tool/`:
  `// Copyright (c) <year>, Sudipto Chandra` /
  `// All rights reserved. Check LICENSE file for details.`
  Keep existing years; new files use the current year. `example/` files
  carry none: README shows them verbatim.
- **Bytes in, bytes out:** public converters take `List<int>` and return
  `Uint8List`. Respect typed-data view offsets (`sublistView`, never a bare
  `.buffer`), and never return a view of the caller's input.
- **Code layout in `lib/`:** readable first, simple code over clever code.
  - One concern per file, and short files (about 150 lines at most): split
    a file that mixes concerns or grows past that.
  - Place code by concern, as in Layout: constants, byte reading and
    writing, limits and the converter base in `core/`; each transform
    family, both directions, in `algorithms/`; the encoder's and decoder's
    own steps in `encoding/` and `decoding/`, which mirror each other
    (`header.dart`, `block.dart`). The public classes in `src/` stay thin:
    argument checks and the block loop.
  - Every file is a library of its own (no `part`), imported by relative
    path. A helper two libraries need gets a public name in one of them,
    never a copy; it stays out of `lib/openzl.dart`'s `show` lists.
  - Every `if`, `else`, `for` and `while` body is a braced block on its own
    lines, even a lone `return` or `throw`.
  - A layout change changes nothing else: no speed tweaks bundled in, no
    benchmarks unless asked, and no folders beyond the ones named. Prove it
    with byte-identical frames and decoded output before and after (every
    graph over a corpus, hashed), an unchanged `dart doc` API index, and
    the preflight.
- **Errors:** messages say what is wrong, not the data
  (`'Invalid LZ4 match'`); tests match the whole text with `throwsWith`.
- **Tests:** written and run as the `testing` skill describes (references
  and where each test lives: `.claude/testing-notes.md`).
- **Commits and CHANGELOG.md:** through the `commit-and-changelog` skill,
  which sets the shape; repository specifics in
  `.claude/commit-and-changelog-notes.md`. Unreleased changes go under
  `# _next_`; never edit a released section. The top section becomes the
  release notes. **PRs:** no bot footer.
- **README:** keep "Compatibility and limits" exact. A new graph gets a
  row in the "Supported graphs" table. The Quickstart block after
  `<!-- file: example/openzl_example.dart -->` is that file verbatim: change
  the file, run it, and copy it in, with the output the text quotes. Keep
  the counts in "Testing and reliability" (fixtures, versions, reference
  frames) in step with the fixtures and `tool/check_reference.dart`.

## Traps

- **`hash32` picks its path** with `identical(1, 1.0)`, true only on
  dart2js. Test both paths through `useBytes:`.
- **Fixtures come from the C library.** Regenerate them with
  `tool/reference.c` at the pinned revision; never edit a frame by hand.
- **CI workflows** change only when the task is about CI, never bundled with
  code.
- **Moving code between libraries:** keep `ByteConverter` the common
  supertype of the encoder and decoder. Without it a list of both infers
  `Converter<List<int>, List<int>>`, whose `startChunkedConversion` has no
  `addSlice`. A library doc comment that names a class must import it
  (`comment_references`).
- **Line coverage hides one-line branches:** `if (x) y();` counts as run
  when only the condition ran. Bracing such lines surfaced two untested
  Zstandard header paths; close each with a test whose frame the C library
  accepts.
- **`.buffer` is a new object on each access** on the VM. To ask whether a
  result views its input, use `identical(result, view)`, never
  `identical(a.buffer, b.buffer)`.

## Definition of done

- **Every change:** the `preflight` skill is all green; no new `// ignore:`,
  runtime dependency or SDK change; headers on new files; no unrequested
  change to `.github/workflows/` or the `pubspec.yaml` version.
- **Frame reading or writing:** also the reference comparison
  (`.claude/testing-notes.md`) when the C helper is built.
- **Bug fix:** every step of the `bug-fix` skill (notes in
  `.claude/bug-fix-notes.md`).
- **New transform:** every step of the `new-transform` skill.
- **Performance:** before/after numbers from the same machine (`benchmark`
  skill) and identical frames; no measured gain → revert.
- **Docs:** samples run (`dart run example/openzl_example.dart`); README,
  example and dartdoc agree.

## Escalation

**Proceed without asking:** internal refactors that keep every exported
signature and the frames the encoder writes, tests and fixtures from the
C library, doc fixes, measured perf work.

**Ask first:** any change to an exported name, signature or behavior; a
change to the frames the encoder writes or to the frames the decoder
accepts; any dependency or SDK constraint change; version bumps and release
steps; edits to `.github/workflows/`, `.pubignore`, `analysis_options.yaml`,
`dart_test.yaml`.

**Never**, unless the maintainer explicitly and unambiguously asks:
`dart pub publish`, pushing a `v*` tag, force-push, deleting tests, weakening
lints, committing `dependency_overrides`.

**When something fails and you don't know why:** reproduce it minimally,
report the command and output with your best hypothesis; never retry until
green, skip-tag, or widen a tolerance.
