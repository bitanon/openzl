# Testing: notes for openzl

Read with the shared `testing` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/testing/SKILL.md>,
or `../agent-skills/plugins/dart/skills/testing/SKILL.md`). These notes add only
what it cannot know, and win where the two disagree.

## Layout

```text
test/
  openzl_test.dart        known answers from the C library, round trips,
                          checksums, ownership, stream adapters, boundaries
  decoder_test.dart       rejection, truncation and single-bit mutation
  benchmark_test.dart     VM only: the benchmark corpus, ratio table, report
                          and README sync tool
  compare/
    bitpack_test.dart     bit packing against the OpenZL spec: byte scan,
                          bit placement, headers, every width and offset
  fixtures/
    openzl_vectors.dart   frames written by Meta OpenZL at the pinned revision
  utils.dart              fromHex and the throwsWith matcher
```

## References

- **Meta OpenZL**, at the revision named in README.md, through the C
  program `tool/reference.c`. `test/fixtures/openzl_vectors.dart` records
  the graph selector, version, flags, plaintext hex, frame hex and, when the
  Dart encoder must match byte for byte, its graph. Keep the revision and
  the generation command beside the fixtures.
- **Both directions:** README's "Interoperability check" builds
  the C program. `dart run tool/check_reference.dart build/reference`
  (`build/reference.exe` on Windows) regenerates the C fixtures in memory
  and decodes Dart frames with the C library. Keep unit tests independent
  of the executable, so they run on node and Chrome.

## Traps

- Valid encoders may choose different graphs and LZ4 matches: compare the
  original bytes after decoding with the C library, and assert identical
  frames only where the graph and representation are deterministic. A
  round trip alone misses matching encoder and decoder errors.
- Exercise views at an offset, plain byte lists, bit widths around byte
  boundaries, varints around 127/128, and sizes on both sides of a block.
- With checksums on, a mutation stops at the checksum. Test malformed
  frames with checksums off too, to reach each transform's validation.
