# Optimize: notes for openzl

Read with the shared `optimize` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/optimize/SKILL.md>,
or `../agent-skills/plugins/dart/skills/optimize/SKILL.md`). These notes win
where the two disagree.

- **Measure** with the `benchmark` skill (`.claude/benchmark-notes.md`).
- **Hot paths:** `_autoPlan`, `numericPlan` and `Plan.size`
  (`lib/src/encoding/`) for automatic selection, `algorithms/delta.dart` and `bitpack.dart` for
  integer scans and bit packing, `algorithms/lz4.dart` for matching and
  copying, `algorithms/fse.dart` and `huffman.dart` for entropy coding,
  `algorithms/tokenize.dart` for tokens. Tokenizing spends most of its
  encode time planning the index stream, not hashing.
- **Bounds checks:** the FSE coders, the Huffman decoders and `_gather` in
  `tokenize.dart` skip them in AOT code, each with a comment proving its
  indices in range; keep the proof true. `encodeHuffman` keeps them: its
  output is sized from a total counted in another pass. The tokenize hash
  loop keeps them too: they cost 3%, hidden by random table reads.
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
