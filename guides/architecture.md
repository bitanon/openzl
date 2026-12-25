# Architecture

This guide is for contributors. It walks through the source in `lib/`: where
each part lives, what happens when a frame is written and read, and the
rules that keep decoding safe. Read [How OpenZL works](how-openzl-works.md)
first for the frame format itself.

## Layout

```text
lib/
  openzl.dart            exports only, with show lists
  src/
    codec.dart           OpenZLCodec and the openzl constant
    encoder.dart         OpenZLEncoder: input checks, 1 MiB blocks
    decoder.dart         OpenZLDecoder: limits, the block loop
    graph.dart           OpenZLGraph
    core/                shared by both directions
      format.dart        magic, version, TransformId
      reader.dart        ByteReader: bytes and varints, bounds checked
      writer.dart        bytes and varints out
      limits.dart        input and output limits, WorkBudget
      converter.dart     ByteConverter, the base of both converters
      parallel.dart      blocks spread over isolates
      parallel_web.dart  the same one by one, on the web
      checksum.dart      the low 32 bits of XXH3
    algorithms/          one transform family per file, both directions
      bitpack.dart  unpack.dart  constant.dart  delta.dart  lz4.dart
      transpose.dart  zstd.dart  field_lz.dart  quantize.dart
      bits.dart  fse.dart  huffman.dart  legacy_entropy.dart  tokenize.dart
      range_pack.dart  divide_by.dart  sparse.dart  pivco.dart
      partition.dart  lz.dart  sentinel.dart  endian.dart  float.dart
      bit_split.dart  merge_sorted.dart  delta64.dart  delta64_web.dart
      repeats.dart  repeats_web.dart
    encoding/            the encoder's own steps
      header.dart  block.dart  plan.dart  select.dart  numeric.dart
      entropy.dart  backend.dart  tokens.dart  fields.dart  records.dart
      layout.dart
    decoding/            the decoder's own steps
      header.dart  block.dart  nodes.dart  restore.dart  join.dart
      transforms.dart
```

Every file is a library of its own, imported by relative path. Only the
five names in `lib/openzl.dart`'s `show` lists are public; anything else
can change freely. `encoding/` and `decoding/` mirror each other, so the
code that writes a frame header sits across from the code that reads it.

## Writing a frame

`OpenZLEncoder.convert` in `encoder.dart` does four things:

1. Checks the input: its length against `maxInputSize` and the 32-bit size
   field, and that `delta32` gets whole words and `transpose` and `fields`
   whole records. `toBytes` in `converter.dart` copies a plain list and checks
   that each value is a byte; a `Uint8List` is used in place.
2. Writes the frame header with `writeHeader` (`encoding/header.dart`):
   magic and version, flags, one serial input, the content size and the
   header checksum.
3. Splits the input into blocks of 1 MiB, rounded down to whole records
   for `transpose` and `fields`, and for each block asks `choosePlan`
   (`encoding/select.dart`) how to store it.
4. Writes each block with `writeBlock` (`encoding/block.dart`), with
   its content and block checksums, then a zero byte that ends the frame.
   A frame of one block, header and final zero included, is written in one
   buffer.

`OpenZLCodec.encodeParallel` writes the same frame. Blocks do not depend on
each other, so `convertBlocks` in `core/parallel.dart` hands them to
isolates in turn, and the frame joins what they return. On the web, a
conditional import takes `parallel_web.dart` instead.
A `Plan` (`encoding/plan.dart`) is the stream a block stores plus the
transforms that undo it, **in decoder order**: the transform the encoder
applied first comes last. A plan made with `Plan.join` starts instead with
a transform that reads several streams, such as a transpose split, Huffman
or FSE, and holds the plans of those streams; the block then stores one
stream for each plan without a join, laid out as the decoder routes them.
A plan's `size` counts the transform table, the private headers and the
streams, which is what lets `_autoPlan` compare candidates fairly: it
builds the stored plan, a constant, LZ4, bit packing and the numeric plans
of `numeric.dart`, and keeps the smallest. Each candidate gets a budget,
the size of the best one so far, and gives up early when it cannot beat
it. Then, when the best plan still shrinks the block less than 16 times,
`entropyPlan` in `entropy.dart` tries Huffman or FSE, whichever is
smaller once FSE's slower encoding is paid for, and `steppedPlan` the same
on the differences between bytes, if the first 4 KiB promise it. Its win
marks the block as single bytes, which skips the tokens and the integer
layouts below, unless the stream is a field of wider integers. `tokenPlan` in
`tokens.dart` tokenizes a whole block of integers that repeat few values:
`tokenBits` judges each width on the first 8 KiB, by the entropy of the
indices or of their steps, and again on the first 64 KiB if those hold more
values than 8 KiB can repeat often, except in text; and `tokenizeInts` hashes the block, sorts the
distinct values and writes the indices. Its alphabet and indices are
planned by `_autoPlan` again, the alphabet in at most eight nodes. Last,
`reshapePlan` in `backend.dart` tries the Zstandard chains and the splits
of integers into one stream per byte position, each column planned by
`_autoPlan` again. Values whose differences are as wide as they are, such
as most floats, are split only by byte position: `columnWidth` picks
records of 2, 4 or 8 bytes by the entropy of each column of the first
4 KiB, and Zstandard runs on the whole block only if its sample promised
the target too. The chains and splits are ranked on a 16 KiB sample, a
split winning only by a sixteenth, and each is kept only if it saves a
sixteenth; tokens are kept only if they save a sixteenth over the result.
A sample misses what repeats further apart, and may be a header, so
`_gainsLater` corrects what Zstandard promises by what LZ4, which has run
on the whole block, gains there over the sample. Without it, `auto` wrote
a quarter to a third more than `zstd` for many programs and libraries.
Planned first, tokens also bound the sample: a chain that does not
promise less than 16/15 of their size is not run on the whole block,
which spares the costliest step when tokens win. Above level 3 size
decides alone between these: a split that wins the sample by any lead is
compared with Zstandard on the whole block, and tokens lose only to a
plan no larger. Otherwise a higher level could write a larger frame, once
Zstandard came close enough to replace a smaller plan. The coders live
in `algorithms/huffman.dart` and `algorithms/fse.dart`, beside their
decoders. `Plan.work` bounds what a plan costs the decoder's
`WorkBudget`, and a split that would pass it is dropped. The 64-bit
differences live in `delta64.dart`, which hands them to `delta64_web.dart`
on dart2js, where an `int` holds only 53 bits exactly.

The `fields` graph cuts each block into a stream per field with
`splitFields` in `algorithms/transpose.dart`, plans each field with
`_autoPlan`, tokens included, and joins them with split by struct:
`splitPlan` in `fields.dart`. Other blocks take at most 64 transforms, but
16 fields of deltas alone take 81, so a split block may take up to 1,024.
What bounds it is the `WorkBudget`, which charges each transform 4 KiB on
top of its bytes: while a small block passes it, the field that takes the
most transforms is planned again in fewer, but not in fewer than an equal
share, until the split fits or is down to 64. A split trimmed to less than
three quarters of the transforms its fields want may end larger than the
block planned whole, so both are compared. A block that
the split would not make smaller than storing it, or that would still pass
the `WorkBudget`, is planned whole.

`auto` first asks `recordPlan` in `records.dart` whether a block holds
records. `recordWidth` in `layout.dart` counts, for each distance up to 64,
the bytes that equal the one that far before them (`repeats` in
`algorithms/repeats.dart`, eight bytes a step), and takes the shortest
distance that nearly reaches the highest count, if that count stands out
from the median. Widths of 1, 2, 4 and 8 are left to the integer plans.
`recordFields` then prices each field a record may hold by its entropy, as
bytes, ZigZag deltas or values, and picks the cheapest layout by dynamic
programming. That estimate decides alone whether the split is built: a
trial split of a sample costs more, since each Zstandard call takes about
half a millisecond to set up, and its headers hide what a split saves on
the whole block. The rest of `_autoPlan` runs on 16 KiB of the records to
tell what the whole block would take, and on the whole block only when the
split saves less than a quarter of that, or when `recordsRepeat` finds that
three quarters of the records repeat an earlier one whole. Blocks cut records anywhere, so
fields may start at any multiple of the bytes that the width and 8 share,
and split N joins the bytes after the last whole record.

## Reading a frame

`OpenZLDecoder.convert` in `decoder.dart` runs the mirror image:

1. Checks the negative output limit and `maxInputSize`, and wraps the
   frame in a `ByteReader`, which throws "Truncated OpenZL frame" on any
   read past the end.
2. Reads the header with `readHeader` (`decoding/header.dart`): version
   8 to 28, flags, one serial input, a known size within `maxOutputSize`,
   and the header checksum.
3. Creates a `WorkBudget` for the frame, then reads blocks with
   `readBlock` (`decoding/block.dart`) until the end marker. Versions
   before 21 hold one block.
4. Rejects trailing bytes, a total that differs from the header's size,
   and a frame without blocks.

Inside `readBlock`:

- `readPayload` (`decoding/nodes.dart`) reads the transform table and
  the block's streams. The custom flags must be zero, only muxed lengths
  may write two streams, and only the splits may take a variable number
  of inputs. Each transform reads the streams after those of the one
  before it and writes later, unused streams; the stored streams fill the
  rest, and the last stream is the block.
- The block checksum is verified over the compressed bytes before any
  transform runs.
- `readBlock` then undoes the transforms from first to last. A chain over
  one stored stream updates one stream in place. Otherwise each transform
  receives its inputs in reverse order, as the C library hands them over,
  and its outputs go to their streams. `restoreNode`
  (`decoding/restore.dart`), and `restoreJoin` and `restoreMux`
  (`decoding/join.dart`) for transforms that read several streams, track
  each stream's kind (serial, numeric or struct) and element width, so a
  transform only receives the input it can take.
- Each transform lives in `decoding/transforms.dart` as a `restore...`
  function that checks the version and the private header, then calls the
  algorithm in `algorithms/`.
- The block's content checksum is verified on the result. A stored block
  views the frame, which may be the caller's input, so it is copied before
  it is returned.

## Bounded decoding

Three rules keep a hostile frame from costing more than its output limit:

- **Check before allocating.** Every size read from the frame goes through
  `checkOutputSize` (`core/limits.dart`) against what is left of the
  output limit, before any buffer of that size exists. This holds for
  intermediate streams too: a transform's output can exceed the remaining
  output by at most 64 KiB, room for the largest table of Huffman weights.
- **Charge the work.** Each transform that writes a new buffer charges its
  length plus 4 KiB to the frame's `WorkBudget`, which starts at eight
  times the declared output plus 64 KiB. A chain of cheap transforms cannot
  multiply the work.
- **Fail with `FormatException`.** Anything the decoder does not support
  or that does not add up throws `FormatException` with a message that
  says what is wrong, never the data. Invalid arguments from the caller
  throw `ArgumentError`.

The Zstandard transform calls the `archive` package with
`throwOnError: true`; without it, corrupt input decodes to whatever came
out.

The FSE coders in `algorithms/fse.dart`, the Huffman decoders in
`algorithms/huffman.dart` and the lookup of tokens in
`algorithms/tokenize.dart` skip the Dart VM's bounds checks in
ahead-of-time code (`@pragma('vm:unsafe:no-bounds-checks')`). A comment
above each proves every index in range whatever the frame holds; a change
to such a function must keep that proof true, and the tests run compiled
too, with `dart test -p vm -c exe`.

## The converter base

`OpenZLEncoder` and `OpenZLDecoder` both extend `ByteConverter`
(`core/converter.dart`). It provides the chunked sink that buffers a stream
and enforces `maxInputSize` chunk by chunk. It also keeps a common
supertype: without it, a list holding both converters infers
`Converter<List<int>, List<int>>`, whose chunked sink lacks `addSlice`.
Keep it when moving code.

## The web

On dart2js, integers are doubles, exact to 53 bits, and bitwise operations
work on 32 bits. Keep products below 2^53 and shifted values within 32
bits; the comments in `lz4.dart` and `numeric.dart` show how. `hash32` in
`checksum.dart` picks its path with `identical(1, 1.0)`, which is true only
on dart2js, and the tests cover both paths through its `useBytes`
argument. `lib/` never imports `dart:io`.

[All guides](README.md) · Next: [Contributing](contributing.md)
