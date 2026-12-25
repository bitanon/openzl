# _next_

The default codec finds fixed-width records on its own and compresses each
of their fields separately, and writes smaller frames of images, sound,
programs and many other files.

- ✨ **New**
  - `OpenZLCodec.encodeParallel` writes the same frame as `encode` in the
    background, its blocks spread over `isolates`, 4 by default. On the VM,
    four encode 4 MiB or more about 3x as fast. The web has no isolates and
    encodes one block at a time.
- 🔧 **Improvements**
  - `OpenZLGraph.auto` looks for records of 3, 5 to 7 or 9 to 64 bytes in
    blocks of 4 KiB or more, guesses their fields and stores each in
    streams of its own, as `OpenZLGraph.fields` does with the widths you
    name, when that saves a sixteenth. 1 MiB of 16-byte log records takes
    203 KiB instead of 369, of 24-byte trades 111 KiB instead of 328, of
    RGB pixels 352 KiB instead of 897, and of text lines of one width 91
    KiB instead of 303. Records of 2, 4 and 8 bytes are read as integers,
    as before. openzl 0.4.0 decodes these blocks, and Meta's C library does
    too; openzl 0.3.0 does not.
  - `auto`, `transpose` and `fields` also Huffman or FSE code the
    differences between bytes, when that saves a sixteenth in a whole block
    or a field. Three of four RGB photos shrink by 14% to 46%, grayscale
    ones by 17% to 24%, 8-bit sound by 10% and many 16-bit WAV files by 2%
    to 28%; an occasional file grows by up to 2%. The same decoders read
    these blocks.
  - Records of many fields take as many transforms as their fields need, up
    to 1,024 a block instead of 64. With `fields`, 1 MiB of records of 16
    integers takes 256 KiB instead of 359, of 20 sensors 265 instead of 547,
    and small blocks of many fields shrink too. openzl 0.4.0 and Meta's C
    library decode them.
  - `auto` and `transpose` judge a block by more than its first 16 KiB,
    which said little about files that begin with a header or repeat far
    apart. With `auto`, programs and libraries take about a tenth less in
    all, and some nearly a third less; JSON files take a fifth less.
  - `auto` compresses tables whose rows repeat whole, and integers of up to
    about 4,000 distinct values, much better: 1 MiB of 5,000 rows in random
    order takes 124 KiB instead of 416, and 256 KiB of 1,000 codes 83
    instead of 118. The same decoders read all of these blocks.
  - Above `level` 3, the default, `auto`, `transpose` and `fields` keep the
    smaller of two plans that come close, so a higher level seldom writes a
    larger frame: 1 MiB of float32 readings took 14% more at level 12 than
    at 3, and of 32-bit codes 5% more at level 9; both now take the same.
- ⚡ **Performance**
  - On the x64 Dart VM (AOT), `auto` encodes 1 MiB of such records faster:
    about 1.4x for the log records, 1.7x for the trades and 1.6x for the
    RGB pixels and the text lines. Grayscale photos encode 1.2x to 3.5x
    faster, and RGB photos between 1.3x faster and 2.1x slower.
  - Smaller frames take longer to decode where more streams or passes undo
    them: the log records 1.2x as long, 8-bit sound 1.7x, RGB pixels 1.9x
    and RGB photos up to 2.6x. The trades decode 1.7x faster.
  - Most other data encodes within a tenth of its time before. Small text
    files whose bytes look like records take up to 1.7x as long, and
    records that repeat whole, which LZ4 alone shrank 2 to 6 times, up to
    10x.
  - Zstandard now runs on more files, where it makes them smaller: 1,766
    files of many kinds take 1.3x as long to encode in all, for frames 5%
    smaller, and about as long to decode.
  - With more transforms a block, `auto` encodes the records of 16 integers
    2.5x and those of 20 sensors 1.8x faster, but the sensors take 2.8x as
    long to decode. `fields` takes up to 2.6x as long to encode small blocks
    of 20 fields or more, some of which end no smaller.
  - Above level 3, comparing close plans makes `auto` take up to 1.4x as
    long to encode records, integers and photos; text and most files take
    the same.

# 0.4.0

Frames of Meta's LZ, Field LZ, Huffman, FSE, numeric and partition graphs
now decode, `auto` writes much smaller frames of text, floats and repeated
integers, and a Zstandard `level` and a `fields` graph give more control.

- ✨ **New**
  - `level` on `OpenZLCodec` and `OpenZLEncoder`, from 1 to 22, sets
    Zstandard's effort for `OpenZLGraph.zstd` and the Zstandard candidates
    of `auto` and `transpose`. The default, 3, writes the same frames as
    before. At level 9, 1 MiB of logs takes 156 KiB instead of 197 and
    encodes about 4× slower; decoding is as fast at every level.
  - `OpenZLGraph.fields` compresses each field of a record on its own, as
    `auto` would, with the field widths that the new `fields` option of
    `OpenZLCodec` and `OpenZLEncoder` lists. 1 MiB of 16-byte log records
    takes 203 KiB where `auto` takes 361 and `transpose` 227, and of
    24-byte trades 267 KiB instead of 456 and 319, encoded faster than
    `auto` does.
  - The decoder reads frames of Meta's `ZL_GRAPH_FIELD_LZ`, `ZL_GRAPH_LZ`,
    `ZL_GRAPH_HUFFMAN`, `ZL_GRAPH_HUFFMAN_PIVCO`, `ZL_GRAPH_FSE`,
    `ZL_GRAPH_TRANSFORMER_NUMERIC` and `ZL_GRAPH_PARTITION_BITPACK`, of its
    split-by-struct and merge-sorted graphs, and of its float-deconstruct,
    bit-split and big-endian nodes, including blocks that store several
    streams. That adds standard transforms 4, 13 to 19, 24 to 26, 29 to
    33, 35 to 37, 40, 41, 43, 47 to 53 and 63 to 67, in every format
    version that defines them, and delta and ZigZag on 64-bit integers.
- 🔧 **Improvements**
  - `OpenZLGraph.auto` tries more plans for each block and keeps one only
    when it saves enough: Zstandard, a stream per byte position of
    integers or of their differences, Huffman or FSE coding, tokens for
    integers that repeat few values, 64-bit integers and range packing.
    Frames of logs, JSON, CSV and source code shrink by 34% to 40%, 1 MiB
    of 32-bit codes takes 91 KiB instead of 320, 1 MiB of float32 readings
    113 KiB instead of 544, and 10,000 doubles 4,190 bytes instead of
    27,373. Such blocks take up to 2.5× as long to encode, and some decode
    more slowly. openzl 0.3.0 cannot decode the blocks that use Huffman,
    FSE, tokens, range packing or several streams; Meta's C library can.
  - `OpenZLGraph.transpose` stores each byte position of the records in a
    stream of its own, Huffman or FSE coded, when that is smaller: 5,000
    sensor records shrink from 9,517 bytes to 3,521. It takes up to 4× as
    long to encode, and decodes more slowly.
  - The decoder accepts frames that Meta's C library accepts and 0.3.0
    rejected: a private header on a transform that takes none, a stream
    between transforms up to 64 KiB past the remaining output limit, and
    up to 9,999 transforms per block before version 20 and 19,999 from
    it, instead of 64. The work limit still bounds what they cost.
- 📦 **Dependencies**
  - Bump `hashlib` to `^4.2.3`.

# 0.3.0

A pure Dart Zstandard from `archive`, Dart 3.0 support, faster delta and
bit packing on the Dart VM, and guides from beginner to contributor.

- 🔧 **Improvements**
  - `OpenZLGraph.zstd` writes smaller frames: 1 MiB of 32-bit counters
    takes 693,264 bytes instead of 743,489. Every decoder still reads them.
- ⚡ **Performance**
  - On the x64 Dart VM (AOT), the default codec decodes 1 MiB of 32-bit
    counters about 1.6× faster. `OpenZLGraph.delta32` encodes 1 MiB about
    2× faster and decodes it about 1.5× faster, and `OpenZLGraph.bitpack`
    encodes 1 MiB of text about 2× faster. The encoded bytes are unchanged.
  - `OpenZLGraph.zstd` encodes 1 MiB 1.25× to 2× faster and decodes
    counters and random bytes 1.6× to 2.1× faster on the x64 Dart VM (AOT).
    Decoding 1 MiB of repetitive text is about 1.7× slower.
- 📝 **Documentation**
  - Thirteen guides in `guides/`, from getting started to contributing.
    The API reference groups every symbol in three categories, codec and
    streams, graphs, and untrusted frames, each with its guide as its page.
  - `example/showcase_example.dart` compares frame sizes with Zstandard and
    shows how the decoder rejects bad frames. The README shows its output
    and adds recipes for records, comparing graphs and frames from outside.
- 📦 **Dependencies**
  - Replace `zstd_neo` with `archive` `^4.7.1` for the Zstandard transform.
    It writes the same frames on the VM and the web.
  - Lower the SDK constraint to `^3.0.0` from `^3.13.5`.

# 0.2.0

Bounded decoding work and stream input, smaller frames for repeated
words, and faster encoding on the Dart VM.

- 💥 **Breaking Changes**
  - The decoder bounds the work of a frame's transforms: each counts the
    bytes it writes plus 4 KiB, up to eight times the output size plus
    64 KiB. Frames that need more, in any version from 8 to 28, are now
    rejected with `FormatException`: a 471-byte frame of 61 delta passes
    over a 64 MiB constant took 8.6 seconds to decode, and a 1 MiB frame of
    one-byte Zstandard blocks 24 seconds. Meta's C library decodes such
    frames, but neither it nor this encoder writes them.
- ✨ **New**
  - `maxInputSize` on `OpenZLCodec`, `OpenZLEncoder` and `OpenZLDecoder`
    limits the input of a conversion. Larger input throws, and a stream
    fails at the chunk that passes the limit instead of buffering on.
- 🔧 **Improvements**
  - A repeated 16- or 32-bit word compresses to a constant stride: 1 MiB of
    one repeated word now takes 48 bytes instead of 4,158.
- ⚡ **Performance**
  - On the x64 Dart VM (AOT), the default encoder was about 4.7× faster
    on 1 MiB of consecutive 32-bit counters. For 1 MiB of random bytes,
    `OpenZLGraph.bitpack` encoded about 13× faster and decoded about 7×
    faster. The encoded bytes are unchanged.
- 🐛 **Fixes**
  - A small Zstandard block no longer keeps the decoder's 128 KiB of slack
    after its output, which a frame of many such blocks multiplied.
  - Chunked conversions and stream adapters reject values outside 0 to 255
    with `ArgumentError`, as `convert` does. They kept only the low byte:
    `[300, 1]` was encoded as `[44, 1]`.
- 📝 **Documentation**
  - The Quickstart compresses timestamps, 4,000 bytes to 46, which
    Zstandard alone cannot compress. The README says that text compresses
    best with `OpenZLGraph.zstd`.

# 0.1.0

The first release: pure Dart OpenZL compression that writes version 28
frames and reads versions 8 to 28, on the VM, JavaScript and WebAssembly.

- ✨ **New**
  - `OpenZLCodec`, and `openzl`, its default instance, encode a byte list
    into one OpenZL frame and decode it again. The decoder reads frames of
    versions 8 to 28 with one serial input and a linear graph of standard
    transforms.
  - `OpenZLGraph` picks how each 1 MiB block is encoded: `auto` keeps the
    smallest of stored bytes, constants, bit packing, 8-, 16- and 32-bit
    delta pipelines and LZ4; `store`, `bitpack`, `delta32`, `transpose`,
    `lz4` and `zstd` force one.
  - XXH3 header, block and content checksums, written by default and
    verified whenever a frame has them.
  - `maxOutputSize` limits the decoded size, 256 MiB by default.
    `OpenZLEncoder` and `OpenZLDecoder` are `dart:convert` converters that
    also transform streams.
