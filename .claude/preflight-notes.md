# Preflight: notes for openzl

Read with the shared `preflight` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/preflight/SKILL.md>,
or `../agent-skills/plugins/dart/skills/preflight/SKILL.md`). These notes win
where the two disagree.

## Commands

| Gate | Command | When |
|---|---|---|
| integration | `cd test_integration && dart pub get && dart run main.dart`, then `dart run tool/check_integration_api.dart` | always |
| AOT tests | `dart test -p vm -c exe` | a function marked `vm:unsafe:no-bounds-checks` (`algorithms/fse.dart`, `huffman.dart`, `tokenize.dart`), or what it is passed, changed; or a file of `encoding/`, since native code once planned a block differently (`optimize-notes.md`, late fields) |
| reference | `dart run tool/check_reference.dart build/reference` (`build/reference.exe` on Windows) | frame reading or writing changed and the C helper is built; report it apart from the CI gates |
| API docs | `dart doc --output build/doc`: 0 warnings, and the 3 category pages in `build/doc/topics/` | a doc comment, `{@category}` line, guide or `dartdoc_options.yaml` changed |
| examples | `dart run example/openzl_example.dart` and `dart run example/showcase_example.dart`; their output matches the README and `screenshots/showcase.png` | an example, the encoder or a guide changed |

## On failure

- **integration:** the run ends with "All checks passed." or throws, listing
  the failed checks; each one is a finding. The API check lists any public
  element `test_integration/` never uses; see the `integration` skill.
- **reference:** a mismatch names the graph, length and input kind.
  Reproduce it with the C helper as `.claude/bug-fix-notes.md` describes.
