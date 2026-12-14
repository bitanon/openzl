# Bug fix: notes for openzl

Read with the shared `bug-fix` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/bug-fix/SKILL.md>,
or `../agent-skills/plugins/dart/skills/bug-fix/SKILL.md`). These notes add only
what it cannot know, and win where the two disagree.

- **Regression tests** go in `test/decoder_test.dart` for a rejected frame
  and in `test/openzl_test.dart` for a valid one. Test rules and
  references: `.claude/testing-notes.md`.
- **Expected values** come from the C library. Pipe a disputed frame's hex
  into the reference helper with arguments `-1 0 0` to decode it; the
  README has the build.
- **Keep the evidence:** the failing bytes, graph, frame version, checksum
  flags and platform. Tell apart an unsupported graph, a corrupt frame and
  a valid frame Dart rejects.
- **Siblings:** check both legacy (versions 8–20) and modern (21+) framing
  when the defect involves sizes, flags, node IDs or checksum ranges.
  Reproduce view-offset bugs with a nonzero offset and keep the backing
  buffer for comparison.
