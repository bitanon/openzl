# Hot paths

Start with `_choose` and `_Plan.size` for automatic selection, `numeric.dart`
for integer scans and bit packing, and `lz4.dart` for matching and copying.
For a proposed shortcut include data that looks compressible in the first
32 samples and changes later. Keep the stored fallback competitive.

Check both overlapping LZ4 matches and long literal runs. Preserve the
32-bit checksum extraction path on JavaScript. Changes to buffer reuse
must leave returned data independent of subsequent changes to the input.
Use the [benchmark notes](benchmark-notes.md) and [testing notes](testing-notes.md).
