# Reproducing codec failures

Preserve the failing bytes, graph, version, checksum flags and platform.
For a disputed frame, pipe its hex into the reference helper with arguments
`-1 0 0`. Distinguish unsupported graphs from corrupt frames and valid
frames rejected by Dart. See [testing notes](testing-notes.md) for fixtures.

Use `test/decoder_test.dart` for rejection and `test/openzl_test.dart` for
valid inputs. Check both legacy and modern framing when the defect involves
sizes, flags, node IDs or checksum ranges. Reproduce view-offset bugs with
a nonzero offset and retain the backing buffer for comparison.
