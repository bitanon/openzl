# Working on openzl

This guide applies to the entire repository. Keep the Dart codec interoperable
with [Meta OpenZL](https://github.com/meta/openzl) and usable on the VM,
JavaScript and WebAssembly. Prioritize correct bytes, bounded decoding and
then speed on the VM.

## Find the right skill

Read the relevant `SKILL.md` and its `.claude/<name>-notes.md` before starting.
The notes supply project-specific commands and exceptions to the shared
[Bitanon Dart skills](https://github.com/bitanon/agent-skills/tree/main/plugins/dart/skills).

| Skill | Use it for |
| --- | --- |
| `new-transform` | Add an OpenZL transform, graph or decoding path |
| `bug-fix` | Reproduce and fix incorrect bytes, crashes or test failures |
| `testing` | Reference fixtures, malformed inputs, cross-platform tests and coverage |
| `integration` | A change to public API or options |
| `security-audit` | Review input validation, allocation limits or other risks |
| `optimize` | Improve hot loops, allocations or graph selection |
| `benchmark` | Measure performance and verify outputs |
| `preflight` | Check readiness against CI |
| `commit-and-changelog` | Group changes, prepare release notes or propose commits |
| `release` | An explicit request to release, tag or publish |

The local [new-transform](.claude/skills/new-transform/SKILL.md) skill lives
here. Shared skills live at `../agent-skills/plugins/dart/skills/<name>/SKILL.md`.
Edit local notes here. Changes to a linked shared skill affect other projects.

### Set up a fresh clone

- For Codex, check out [agent-skills](https://github.com/bitanon/agent-skills)
  beside this repository. Run `dart run tool/link_skills.dart` from this root.
  Pass the checkout path as the sole argument if it lives elsewhere.
  This creates ignored links under `.agents/skills/`. Invoke a skill by name,
  for example `$preflight`. The script can be run again to verify the links.
- For Claude Code, `CLAUDE.md` imports this guide and `.claude/settings.json`
  enables the marketplace. Install the shared plugin once per clone with
  `claude plugin install bitanon-dart@bitanon --scope project`. Invoke it
  with `/bitanon-dart:preflight` or use `/new-transform` for the local skill.
- Other agents can read the skill files directly from the paths above.

## Code map and invariants

- `lib/openzl.dart` defines the public codec, graph enum and conversion
  adapters. Use `package:openzl/openzl.dart` in application code.
  Conversion consumes one complete frame. Chunked adapters buffer until close.
- `lib/src/encoder.dart` chooses a plan per block and emits version 28.
  `decoder.dart` accepts supported linear graphs in versions 8–28.
  Keep the exact compatibility limits in [README.md](README.md) current.
- `wire.dart` holds IDs, byte readers and varints. `numeric.dart` handles
  packing, integer differences and transposition. `lz4.dart` implements
  LZ4 blocks. `checksum.dart` extracts the low word of XXH3.
- Keep the library pure Dart. The native reference program in `tool/`
  is a development aid. Runtime dependencies are `hashlib` and `zstd_neo`.
- Respect typed-data view offsets and ownership. Check lengths before
  allocating or expanding. Reject unsupported or corrupt frames with
  `FormatException`. Invalid API arguments use `ArgumentError`.
- Keep generated output in `build/`, `coverage/`, `doc/api/` and
  `.dart_tool/`. Keep the package and consumer SDK constraints aligned.

## Run checks

CI runs [test.yml](.github/workflows/test.yml) on Dart 3.13.5 and stable.
The [release workflow](.github/workflows/release.yml) reuses those checks
and adds beta and package validation. See the [release notes](.claude/release-notes.md)
for the first publish and tag requirements. Resolve dependencies in both
packages before analysis.

```sh
dart pub get
cd test_integration
dart pub get
dart run main.dart
cd ..
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test -p vm
dart test -p node
dart test -P wasm
```

Run the Wasm command separately with Chrome installed. For VM coverage run
`sh scripts/coverage.sh` or `.\scripts\coverage.bat` on Windows. Each runs
the VM tests and checks line coverage. Use `dart run example/openzl_example.dart`
to exercise the documented example. The [testing notes](.claude/testing-notes.md)
explain how to check both directions against the C implementation.
