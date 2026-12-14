# Evidence for OpenZL changes

- `test/fixtures/openzl_vectors.dart` records the graph selector, version,
  flags, plaintext hex, frame hex and optional byte-exact Dart graph.
  Keep the reference revision and generation command alongside the fixtures.
- `test/openzl_test.dart` checks the wire examples, checksums, ownership,
  stream adapters and data boundaries. `test/decoder_test.dart` covers
  rejection, truncation and mutation. Use `throwsWith` in `test/utils.dart`.
- The README's **Optional interoperability check** gives the native build.
  Run `dart run tool/check_reference.dart build/reference` or use
  `build/reference.exe` on Windows. It regenerates C fixtures in memory and
  validates Dart frames with the C decoder. Keep unit tests independent
  of the executable so they run on Node and Chrome.
- Valid encoders may choose different graphs and LZ matches. Compare original
  bytes after external decoding. Assert identical frames where the graph
  and representation are deterministic. A Dart round trip alone misses
  matching encoder and decoder errors.
- Exercise offset views, ordinary byte lists, bit widths around byte
  boundaries, varints around 127/128, and sizes on both sides of a block.
  For malformed frames, include cases with checksums disabled to reach
  individual transform validators.
