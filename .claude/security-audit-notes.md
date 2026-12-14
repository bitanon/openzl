# Security audit: notes for openzl

Read with the shared `security-audit` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/security-audit/SKILL.md>,
or `../agent-skills/plugins/dart/skills/security-audit/SKILL.md`). These notes
add only what it cannot know, and win where the two disagree.

## Attacker model

The attacker writes the frame bytes a caller decodes, through `convert`,
`decode` or a stream adapter, and sees the error text and how long a decode
takes. They choose the frame version, graph, sizes, private headers and
checksums: XXH3 detects corruption and authenticates nothing. Scope:
SECURITY.md (what is in scope and what is not).

## Surfaces

- **Frame, block and node parsing** (`decoder.dart`, `decoding/`,
  `core/reader.dart`): trace each allocation size through the frame,
  block, private headers and transforms, the cumulative limit across
  blocks, and the work per output byte across a chain of up to 64
  transforms (`core/limits.dart`).
- **Transforms** (`algorithms/`): LZ4, bit unpacking, constants, deltas and
  ZigZag, transposition, and the nested Zstandard output limit
  (`archive` in strict mode; it stops a block past the declared size).
- **Arithmetic:** overflow and JavaScript integer precision in every size
  computation; empty blocks and empty streams.
- **Stream adapters:** they buffer encoded input until close; only
  `maxInputSize` caps that buffer, not the output limit.
- Keep the optional C fixture helper out of the runtime dependency path.
