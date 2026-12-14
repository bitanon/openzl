# Optimize: notes for openzl

Read with the shared `optimize` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/optimize/SKILL.md>,
or `../agent-skills/plugins/dart/skills/optimize/SKILL.md`). These notes win
where the two disagree.

- **Measure** with the `benchmark` skill (`.claude/benchmark-notes.md`).
- **Hot paths:** `_choose` and `_Plan.size` for automatic selection,
  `numeric.dart` for integer scans and bit packing, `lz4.dart` for matching
  and copying.
- **Selection shortcuts:** try a proposed shortcut on data that looks
  compressible in the first 32 samples and changes later. Keep the stored
  fallback competitive.
- **LZ4:** check both overlapping matches and long literal runs.
- **Checksums:** keep the 32-bit extraction path of `hash32` on
  JavaScript.
- **Ownership:** buffer reuse must leave returned data independent of later
  changes to the input.
- **Proof:** identical frames for deterministic graphs, and the reference
  comparison in `.claude/testing-notes.md`.
