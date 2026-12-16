# _next_

LZ, Field LZ, Huffman, PIVCO Huffman, FSE, numeric transformer, partition,
struct split, float, bit split and merge sorted decoding, and blocks that
store several streams. Automatic selection adds Zstandard, Huffman, FSE,
64-bit integers, range packing, a stream per byte position and tokens, a
`level` option sets Zstandard's effort, and a `fields` graph compresses
each field of a record on its own.

- ✨ **New**
  - `OpenZLCodec` and `OpenZLEncoder` take a Zstandard `level`, from 1 to
    22, for `OpenZLGraph.zstd` and the Zstandard candidates of `auto` and
    `transpose`. The default, 3, writes the same frames as before. At level
    9, 1 MiB of logs takes 156 KiB instead of 197 and encodes about four
    times slower; decoding is as fast at every level.
  - `OpenZLGraph.fields` splits records into the fields that the new
    `fields` option of `OpenZLCodec` and `OpenZLEncoder` lists by width,
    and compresses each field on its own as `auto` would, joined by split
    by struct (standard transform 41). 1 MiB of 16-byte log records takes
    203 KiB where `auto` takes 361 and `transpose` 227, and of 24-byte
    trades 267 KiB instead of 456 and 319, encoded faster than `auto`
    does.
  - The decoder reads Field LZ (standard transform 24) and the blocks Meta's
    C library writes for it, which store several streams and join them.
    Frames of Meta's default Field LZ graph, `ZL_GRAPH_FIELD_LZ`, decode.
  - The decoder reads offset and length quantization (standard transforms
    25 and 26) and transpose splits (4 and 30 to 32), which Field LZ
    graphs use for their integers and records.
  - The decoder reads the Huffman and FSE coders of version 15 and later
    (standard transforms 49 to 52), with flatpack (29), tokenization (36
    and 37) and n-way splits (40, 47 and 48). Frames of Meta's
    `ZL_GRAPH_HUFFMAN` and `ZL_GRAPH_FSE` decode, inputs of 100,000
    elements or more included.
  - The decoder reads the Huffman and FSE of versions 8 to 14 (standard
    transforms 15 to 17), so frames of these graphs and of Field LZ decode
    at every version the decoder reads.
  - The decoder reads range packing (standard transform 35), divide-by
    (53) and sparse numbers (66), and delta and ZigZag on 64-bit integers.
    Frames of Meta's `ZL_GRAPH_TRANSFORMER_NUMERIC` decode.
  - The decoder reads PIVCO Huffman (standard transform 67, from version
    27), so frames of Meta's `ZL_GRAPH_HUFFMAN_PIVCO` decode, in blocks
    of any size up to 256 MiB.
  - The decoder reads partitioning (standard transform 64), with its
    presets, so frames of Meta's `ZL_GRAPH_PARTITION_BITPACK` decode.
  - The decoder reads LZ (standard transform 19), the muxed lengths it
    takes (65), whose decoder writes two streams, and sentinel values (18),
    all from version 24, so frames of Meta's `ZL_GRAPH_LZ` decode.
  - The decoder reads split by struct (standard transform 41, from version
    9) and the big-endian numeric and struct conversions (13 and 14, from
    version 21), so frames of Meta's split-by-struct graphs and
    `ZL_Node_convertSerialToNumBE` decode.
  - The decoder reads float deconstruction (standard transform 33) of
    float32, bfloat16 and float16, so frames of Meta's
    `ZL_NODE_FLOAT32_DECONSTRUCT` and its twins decode.
  - The decoder reads bit split (standard transform 63, from version 24)
    on integers of 8 to 64 bits, so frames of Meta's
    `ZL_NODE_BITSPLIT_TOP8`, `ZL_NODE_BITSPLIT_FP` and
    `ZL_NODE_BITSPLIT_BF16` decode.
  - The decoder reads merge sorted (standard transform 43, from version 9),
    so frames of Meta's `ZL_Compressor_registerMergeSortedGraph` decode.
- 🔧 **Improvements**
  - `OpenZLGraph.auto` tries Zstandard on blocks of 256 bytes or more that
    its other candidates shrink less than 16 times, and keeps it when it is
    a sixteenth smaller. On integers of 16 to 64 bits it also tries
    Zstandard after grouping bytes by position, after differences, or
    both. Frames of logs, JSON, CSV and source code shrink by 34% to 40%,
    and of 10,000 doubles from 27,373 bytes to 10,449, or to 4,190 once
    tokenized. Such blocks encode and decode more slowly, at Zstandard's
    speed.
  - The encoder writes blocks that store several streams. `transpose`
    stores each byte position of the records in a stream of its own,
    compressed on its own, when that is smaller, and `auto` does the same
    with the bytes of integers, or of their differences, when it saves a
    sixteenth. Each stream may be Huffman coded (standard transform 50), as
    `auto` also codes whole blocks of 4 KiB or more of uneven bytes, or FSE
    coded (49, with its counts in 52) when that is a thirty-second smaller.
    5,000 sensor records with `transpose` shrink from 9,517 bytes to 3,521.
    These blocks decode more slowly. `auto` takes up to twice as long to
    encode integers, and `transpose` up to four times.
  - `OpenZLGraph.auto` tokenizes blocks of 4 KiB or more of 16, 32 or
    64-bit integers that repeat few values (standard transform 37) when
    that saves a sixteenth: the distinct values, sorted, and for each
    integer its index among them, one byte for up to 256 values and two
    for more, each stream compressed on its own. Sorting turns a walk
    through the values into small steps through the indices. 1 MiB of
    32-bit codes takes 91 KiB instead of 104 with a stream per byte (320
    in 0.3.0), and 1 MiB of float32 readings in steps of 0.01 takes 113
    KiB instead of 212 (544 in 0.3.0). Such blocks take up to twice as
    long to encode as the plans they replace.
  - `OpenZLGraph.auto` also stores each byte position of values in a
    stream of its own when they differ as widely as they range, as most
    floats do, in records of 2, 4 or 8 bytes as the entropy of each
    position in the first 4 KiB suggests. 1 MiB of float32 weights takes
    855 KiB instead of 948, of float32 audio 783 instead of 927, and of
    16-byte records 361 instead of 528. Such blocks take up to 2.5 times
    as long to encode, and decode faster.
  - `OpenZLGraph.auto` reads blocks as 64-bit integers too, and bit packs
    differences that lie in a narrow range away from zero as offsets from
    the smallest one (standard transform 35).
  - A transform that takes no private header, such as a conversion, ZigZag
    or a split, ignores one as Meta's C library does, instead of rejecting
    the frame.
  - A decoded stream between transforms may exceed the remaining output
    limit by 64 KiB: a small block may hold a table of 256 Huffman
    weights, and the C library decodes such frames.
  - The decoder takes as many transforms per block as Meta's C library,
    9,999 before version 20 and 19,999 from it, instead of 64, so frames
    of `ZL_GRAPH_HUFFMAN`, `ZL_GRAPH_FSE` and `ZL_GRAPH_HUFFMAN_PIVCO` on
    1 MiB decode. The work limit still bounds what they cost.
- ⚡ **Performance**
  - On the x64 Dart VM (AOT), the default codec encodes 32-byte inputs
    1.3× to 2× faster and 1 KiB inputs 9% to 16% faster: candidate graphs
    are compared by size without being written. The encoded bytes are
    unchanged.
  - On the x64 Dart VM (AOT), FSE decodes 2.2× to 3× faster, Huffman
    1.8× to 2.4× faster, and Huffman of 16-bit symbols 1.46× faster: they
    read their bits a byte at a time into a window, without bounds checks.
    Frames of Meta's `ZL_GRAPH_FSE` and `ZL_GRAPH_HUFFMAN` benefit too, and
    1 MiB of float32 readings with `transpose` decodes 1.5× faster.
  - On the x64 Dart VM (AOT), tokenized integers (standard transforms 36
    and 37) of 2, 4 or 8 bytes with indices of 1 or 2 bytes decode 6.5× to
    9.9× faster: each value is copied through typed lists, without bounds
    checks, instead of as a range of bytes. Frames of Meta's tokenize
    graphs benefit too.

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
