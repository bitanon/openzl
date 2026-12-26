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
- **Candidate order:** Zstandard on a whole block costs more than any
  other candidate, so plan cheaper ones first and pass their size down as
  a bound its sample must promise (`reshapePlan`'s `below`). Tokens
  planned before Zstandard took 1 MiB of 32-bit codes from 24.8 to 13.2 ms
  and of float32 readings from 32.2 to 25.3 ms, with the same frames.
- **Whole-block checks stay:** a split that wins the 16 KiB sample can end
  20% larger on the whole block, and Zstandard 13% smaller than its sample
  promised, so `reshapePlan` compresses the whole block with both.
- **Tried and lost in `tokenizeInts`:** values stored beside their ids in
  the hash table, and sorting packed value-and-id keys: both within noise.
- **Judging columns:** collision entropy, a fair bound for a whole block,
  reads a column that mixes few and many values (float exponents beside
  fractions) as one of few values, and chose 2-byte records for float32.
  `columnWidth` uses Shannon entropy with Miller and Madow's correction:
  4 bytes for float32, 8 for float64. It runs on every wide or random
  block, so it counts its 4 KiB once by position modulo 8, which the
  columns of 4 and 2 add up, and reads k log k for counts below 64 from a
  table built per call: 36 to 15 µs per block, the same widths.
- **Wide values skip Zstandard's whole-block check** unless its sample
  promised the target: float32 weights went from 12-15 to 8.5-11 ms per
  MiB, with the same frames.
- **Fields move a word at a time** in `splitFields` and `joinFields` when
  the field's width and offset, the record size and the buffer's offset
  are all multiples of 4 or 2: 0.77 to 0.30 ms per MiB both ways, which
  took the `fields` graph's decoding of 16-byte records from 3.07 to
  2.30 ms per MiB. Other layouts stay byte by byte, within noise.
- **Records are priced, not tried:** a trial split of a 16 KiB sample cost
  2-4 ms, since each Zstandard call takes about 0.5 ms to set up and each
  field makes several, and its headers hid what a split saves on the whole
  block (0.99 of the size on a sample, 0.87 on the block). The entropy
  estimate of `recordFields` alone told records (0.78 or less of the
  whole block's plan) from text (0.87 or more) and took JSON lines from
  52% slower to 8-13%. Check a change against real files, not only the
  corpus: 1790 of them gave the same frames but one, 55% smaller.
- **Byte differences stop the search:** once `steppedPlan` wins on a block
  or a field of one byte, tokens and the integer layouts cannot help, but
  cost most of the time: skipping them encoded a gray photo 2.6x faster
  than 0.4.0 did, with the same frame as trying them. Not on a field of
  wider integers, where it cost 5%.
- **Stop at 16 times everywhere:** a new candidate must respect the rule
  that a plan of a sixteenth of the block ends the search. Without it,
  records split a repeated line that LZ4 shrinks 250 times: 4 KB less, but
  6x slower to decode.
- **More transforms need the work limit:** raising the cap of 64 for split
  blocks made small ones up to 86% larger, since the split then passed the
  `WorkBudget` and was dropped. Trimming it to what the block may spend
  made none larger, and encodes large blocks of 14 to 20 fields 15-60%
  faster than planning them again to fit 64.
- **Late fields of a plan replaced in a loop:** Dart (3.0.7 to 3.15 beta)
  drops the initializer of a `late` field that is read before a loop and
  again in it, once the loop moves to another object: a wrong value or a
  crash, in native code and in optimized JIT code.
  `while (plan.transforms > n && ...) { plan = ...; }` left the loop after
  one pass. Count in locals, as `splitPlan` does. After changing how blocks
  are planned, compare the frames of an exe with those of one compiled with
  `--extra-gen-snapshot-options=--no-optimize-lazy-initializer-calls`:
  they must be equal.
- **Margins only up to `fastLevel`:** a margin that favors the faster of two
  close plans lets a higher level write a larger frame, once Zstandard
  comes within it: float32 readings grew 14% at level 12, 32-bit codes 5%
  at level 9. After changing a margin, compare every level with level 3.
  What still grows (up to 2.5%) is the Zstandard encoder's own output.
  Tighten only the final comparison, not what the sample must promise:
  that ruled out a plan 18% smaller on the whole block.
- **A sample at the start misleads:** `auto` wrote over 2% more than `zstd`
  for 226 of 1766 real files, 5% of all bytes, while the corpus showed
  nothing: compare the two over real files after a change. What LZ4 gains
  on the whole block over the sample corrects it at no cost where the
  sample already promises enough: 4.7% smaller in all, none larger, 12%
  slower to encode. Counting LZ4 gains below an eighth gave 0.1% more and
  cost a CSV 37%, so they count only above `fastLevel`. A sample from the
  middle of the block made as many files larger as smaller.
- **Time every graph, not only `auto`:** bytes grouped by position always
  start unlike the rest, so the LZ4 rule fired for `transpose` too: 23-62%
  slower for the same size on 9 of 36 inputs, seen only in the benchmark
  tables. Asking the columns' size first, which is needed anyway, removed
  that and kept the gains. Planning the columns before all else made text
  up to 9% larger and random bytes twice as slow.
- **Repeated rows hide in fields:** each field codes again which row it is.
  Comparing LZ4 on a stitched sample with the block fired on rows that
  never repeat (4.6x slower); hashing whole rows costs 0.5 ms per MiB.
- **Guide sizes move with the encoder:** recompute every size the guides
  and the showcase quote after a change to `auto`.
- **LZ4:** check both overlapping matches and long literal runs.
- **Checksums:** keep the 32-bit extraction path of `hash32` on
  JavaScript.
- **Ownership:** buffer reuse must leave returned data independent of later
  changes to the input.
- **Proof:** identical frames for deterministic graphs, and the reference
  comparison in `.claude/testing-notes.md`.
