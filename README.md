<h1 align="center">OpenZL</h1>

<p align="center">
  <b>Pure Dart OpenZL compression for bytes and structured binary data.</b>
</p>

<p align="center">
  Automatic selection &middot; Constants &middot; Bit packing &middot; Delta + ZigZag &middot; Record transposition &middot; LZ4 &middot; Zstandard &middot; XXH3 checksums &middot; Streams &middot; Frame versions 8–28
</p>

<p align="center">
  <a href="https://pub.dev/packages/openzl"><img src="https://img.shields.io/pub/v/openzl?label=pub" alt="package version"></a>
  <a href="https://dart.dev/resources/whats-new"><img src="https://img.shields.io/badge/dart-%3E%3D%203.0.0-0175C2?logo=dart&amp;logoColor=white" alt="dart support"></a>
  <a href="https://pub.dev/packages/openzl/score"><img src="https://img.shields.io/pub/likes/openzl?logo=dart" alt="likes"></a>
  <a href="https://pub.dev/packages/openzl/score"><img src="https://img.shields.io/pub/points/openzl?logo=dart&amp;color=teal" alt="pub points"></a>
  <a href="https://codecov.io/gh/bitanon/openzl"><img src="https://codecov.io/gh/bitanon/openzl/graph/badge.svg" alt="codecov"></a>
  <a href="https://github.com/bitanon/openzl/actions/workflows/test.yml"><img src="https://github.com/bitanon/openzl/actions/workflows/test.yml/badge.svg?branch=main" alt="test"></a>
</p>

<p align="center">
  Guides and API reference: <a href="https://bitanon.dev/openzl/"><b>bitanon.dev/openzl</b></a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/bitanon/openzl/main/screenshots/showcase.png" alt="The output of example/showcase_example.dart in a terminal: OpenZL frame sizes against standalone Zstandard for timestamps, temperatures, sensor records, RGB pixels and an access log, then a corrupted frame, 16 MiB of zeros and an output limit, each rejected or bounded" width="900">
  <br>
  <sub>The output of <a href="https://github.com/bitanon/openzl/blob/main/example/showcase_example.dart"><code>example/showcase_example.dart</code></a>, as printed.</sub>
</p>

A pure Dart encoder and decoder for a subset of the
[OpenZL frame format](https://github.com/meta/openzl/blob/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/common/wire_format.h),
from Meta's format-aware compression framework. Frames written here decode
with Meta's C library, and the C library's frames in the supported graphs
decode here. It runs on the Dart VM, Flutter and the web, with no native
OpenZL library or build step. Its only dependencies are
[hashlib](https://pub.dev/packages/hashlib), for XXH3 checksums, and
[archive](https://pub.dev/packages/archive), for the Zstandard transform.

## ✨ Highlights

|     | Feature                            | What you get                                                                                                                                                                                                                                              |
| :-: | ---------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 🧬  | **Format-aware graphs**            | Automatic selection weighs constants, bit packing, 8 to 64-bit delta pipelines, LZ4 and Zstandard for each 1 MiB block, and keeps the smallest, metadata included. Explicit graphs add record transposition and records split by the fields you describe. |
| 🤝  | **Interoperable with Meta OpenZL** | Checked in both directions against Meta's C library at a pinned revision: its frames decode here, and it decodes the frames written here. See [testing](#-testing-and-reliability).                                                                       |
| 🛡️  | **Bounded decoding**               | Lengths are checked before anything is allocated, the output stays within `maxOutputSize`, transform work stays in proportion to the output, and corrupt or unsupported frames raise `FormatException`.                                                   |
| ✅  | **Checksummed**                    | XXH3 checksums of the header, each compressed block and the content are written by default, and always verified when a frame carries them.                                                                                                                |
| 🌍  | **Runs on every platform**         | Pure Dart with no FFI or native build, so the same code runs on the VM, Flutter mobile and desktop, and the web (dart2js and dart2wasm).                                                                                                                  |
| 🔌  | **A `dart:convert` codec**         | `OpenZLCodec` is a standard `Codec`: fuse it with `utf8`, or transform a file stream with `openzl.encoder` and `openzl.decoder`.                                                                                                                          |

## 📦 Install

```sh
dart pub add openzl
```

It needs Dart 3.0.0 or later. One import brings in the codec, its
converters and the graphs:

```dart
import 'package:openzl/openzl.dart';
```

Full API reference:
[openzl library](https://pub.dev/documentation/openzl/latest/openzl/).

## ⚡ Quickstart

The `openzl` codec compresses with automatic graph selection and both
checksums, and decodes any frame this package supports. Here it compresses
a list of timestamps:

<!-- file: example/openzl_example.dart -->

```dart
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:hashlib/codecs.dart';
import 'package:openzl/openzl.dart';

void main() {
  // 1000 timestamps, one minute apart, as 32-bit integers
  final times = Uint32List.fromList([
    for (var i = 0; i < 1000; i++) 1767225600 + 60 * i,
  ]);
  final input = Uint8List.sublistView(times);

  // Compress the bytes into one OpenZL frame, then restore them
  final frame = openzl.encode(input);
  final restored = openzl.decode(frame);

  // Verify
  assert(constantTimeEquals(input, restored));
  print('${restored.length} bytes restored');

  // Compression ratio
  final percent = 100 * frame.length / input.length;
  print('${input.length} bytes => ${frame.length} bytes >>> $percent%');

  // Comparison
  final zstd = ZstdCodec().encode(input);
  print('[zstd] ${input.length} bytes => ${zstd.length} bytes');
}
```

It prints:

```text
4000 bytes restored
4000 bytes => 46 bytes >>> 1.15%
[zstd] 4000 bytes => 2818 bytes
```

Zstandard alone needs 61 times as many bytes: it looks for repeated byte
strings, and no value repeats. OpenZL reads the bytes as
32-bit integers and stores the step between them. The program is also in
the [example](https://github.com/bitanon/openzl/tree/main/example) folder,
beside [`example/showcase_example.dart`][showcase-example], which prints
the tour in the picture above.

## 📚 Guides

Start with the first two, then pick the task at hand. The
[guide index][guide-index] says what each one covers, and the
[API reference](https://pub.dev/documentation/openzl/latest/) groups every
symbol under the same topics.

| Section     | Guides                                                                                                                                                                                                     |
| ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Get started | [Getting started][getting-started] · [How OpenZL works][how-openzl-works]                                                                                                                                  |
| How-to      | [Choosing a graph][choosing-a-graph] · [Shaping data for compression][shaping-data] · [Streams and files][streams-and-files] · [Decoding untrusted frames][untrusted-frames] · [Interoperability][interop] |
| Advanced    | [Performance and platforms][performance-and-platforms]                                                                                                                                                     |
| Contributor | [Architecture][architecture] · [Contributing][contributing] · [Testing][testing] · [Benchmarking][benchmarking]                                                                                            |
| Reference   | [Vocabulary][vocabulary]                                                                                                                                                                                   |

[showcase-example]: https://github.com/bitanon/openzl/blob/main/example/showcase_example.dart
[guide-index]: https://github.com/bitanon/openzl/blob/main/guides/README.md
[getting-started]: https://github.com/bitanon/openzl/blob/main/guides/getting-started.md
[how-openzl-works]: https://github.com/bitanon/openzl/blob/main/guides/how-openzl-works.md
[choosing-a-graph]: https://github.com/bitanon/openzl/blob/main/guides/choosing-a-graph.md
[shaping-data]: https://github.com/bitanon/openzl/blob/main/guides/shaping-data.md
[streams-and-files]: https://github.com/bitanon/openzl/blob/main/guides/streams-and-files.md
[untrusted-frames]: https://github.com/bitanon/openzl/blob/main/guides/untrusted-frames.md
[interop]: https://github.com/bitanon/openzl/blob/main/guides/interoperability.md
[performance-and-platforms]: https://github.com/bitanon/openzl/blob/main/guides/performance-and-platforms.md
[architecture]: https://github.com/bitanon/openzl/blob/main/guides/architecture.md
[contributing]: https://github.com/bitanon/openzl/blob/main/guides/contributing.md
[testing]: https://github.com/bitanon/openzl/blob/main/guides/testing.md
[benchmarking]: https://github.com/bitanon/openzl/blob/main/guides/benchmarking.md
[vocabulary]: https://github.com/bitanon/openzl/blob/main/guides/vocabulary.md

## 🍳 Usage

### Bytes in, bytes out

`encode` and `decode` take a `List<int>` of bytes and return a `Uint8List`.
Each call writes or reads one complete frame. A `Uint8List` is read in
place; any other list is copied first, and each of its values must be a
byte, from 0 to 255.

### Converters and streams

`OpenZLCodec` is a `dart:convert` codec, so it composes with the others:

```dart
final text = utf8.fuse(openzl);
final frame = text.encode('sensor=7 reading=42');
print(text.decode(frame));
```

Its encoder and decoder transform byte streams, such as files from
`dart:io`:

```dart
await File('readings.txt')
    .openRead()
    .transform(openzl.encoder)
    .pipe(File('readings.txt.ozl').openWrite());

final restored = await File('readings.txt.ozl')
    .openRead()
    .transform(openzl.decoder)
    .transform(utf8.decoder)
    .join();
```

The stream adapters collect the whole input and convert it when the stream
closes, so their memory use grows with the input. With `maxInputSize` set,
a stream fails at the chunk that passes the limit instead.

### Options

`OpenZLCodec` takes every option. `OpenZLEncoder` and `OpenZLDecoder` take
the ones for their direction.

```dart
const codec = OpenZLCodec(
  graph: OpenZLGraph.transpose, // see Supported graphs
  recordWidth: 3, // bytes per record, for transpose
  fields: [4, 2, 2], // bytes per field of each record, for fields
  level: 9, // Zstandard level, 1 to 22: smaller and slower when higher
  checksum: false, // omit the XXH3 checksums
  maxOutputSize: 8 << 20, // decode at most 8 MiB
  maxInputSize: 64 << 20, // take at most 64 MiB of data or frame
);
```

### Records

Fixed-size records mix unlike bytes: a timestamp, then an ID, then a
value. Grouping the bytes at each position of a record helps, each group
then compressed automatically: `auto` tries records of 2, 4 and 8 bytes,
and the `transpose` graph takes the width you name. Compressing each field
on its own helps more: the `fields` graph takes the width of each field.

```dart
// 1000 readings of 8 bytes: a 32-bit time, a 16-bit sensor ID and a
// 16-bit value
final records = ByteData(8000);
for (var i = 0; i < 1000; i++) {
  records
    ..setUint32(i * 8, 1767225600 + 10 * i, Endian.little)
    ..setUint16(i * 8 + 4, i % 4, Endian.little)
    ..setInt16(i * 8 + 6, 200 + (i * 7) % 50, Endian.little);
}
final input = Uint8List.sublistView(records);

const readings = OpenZLCodec(graph: OpenZLGraph.fields, fields: [4, 2, 2]);
print(openzl.encode(input).length); // 273, auto
print(readings.encode(input).length); // 198, fields
```

Any decoder reads the frame, since it records its own transforms. The
[shaping data](https://github.com/bitanon/openzl/blob/main/guides/shaping-data.md)
guide shows how to lay out data for even smaller frames.

### Try every graph

The best graph depends on the data. To compare them on yours:

```dart
for (final graph in OpenZLGraph.values) {
  try {
    final size = OpenZLCodec(graph: graph).encode(input).length;
    print('${graph.name}: $size bytes');
  } on ArgumentError catch (e) {
    print('${graph.name}: ${e.message}'); // input shape does not fit
  }
}
```

On the readings above, `auto` writes 273 bytes, as `transpose` does with
its default `recordWidth` of 4, and `zstd` 2,595. Named widths can do
better or worse: `transpose` with `recordWidth: 8` writes 475, `fields`
with its default of one 4-byte field 278, and with `fields: [4, 2, 2]` 198.

### Frames from outside

A frame from a file or the network may be corrupt or built to waste
memory. Decode it with limits that fit your application, and catch
`FormatException`:

```dart
const safe = OpenZLDecoder(maxOutputSize: 1 << 20, maxInputSize: 64 << 10);
try {
  final data = safe.convert(frame);
} on FormatException catch (e) {
  print('Rejected: ${e.message}'); // e.g. OpenZL output exceeds limit
}
```

The
[untrusted frames](https://github.com/bitanon/openzl/blob/main/guides/untrusted-frames.md)
guide lists every error and shows how to authenticate frames.

## 🧬 Supported graphs

OpenZL records the transforms of each block in the frame, so
`openzl.decode(frame)` reads a frame whatever options wrote it.

| `OpenZLGraph`    | What the encoder does                                                                                                                                                                                                                            |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `auto` (default) | Compares candidate sizes including metadata. Tries constants, byte packing, 8/16/32/64-bit delta pipelines, LZ4, Huffman, FSE, Zstandard, integers split into a stream per byte and tokenized integers. Falls back to stored bytes on expansion. |
| `store`          | Frames the original bytes without compression.                                                                                                                                                                                                   |
| `bitpack`        | Uses only the bits needed for the largest byte in the block.                                                                                                                                                                                     |
| `delta32`        | Treats each four bytes as a little-endian integer. Packs ZigZag-encoded differences.                                                                                                                                                             |
| `transpose`      | Groups corresponding bytes of fixed-width records, then applies automatic selection to all groups, or to each group in a stream of its own.                                                                                                      |
| `fields`         | Splits fixed-width records into the fields `fields` describes, then applies automatic selection to each field in streams of its own.                                                                                                             |
| `lz4`            | Uses the standard LZ4 block transform.                                                                                                                                                                                                           |
| `zstd`           | Uses OpenZL's Zstandard transform at `level`, 3 by default.                                                                                                                                                                                      |

For example, to compress a list of interleaved RGB samples, set the record
width to three. Each block will group red, green and blue bytes separately.

```dart
const rgb = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
final frame = rgb.encode([12, 35, 70, 12, 36, 71, 12, 37, 72]);
final pixels = openzl.decode(frame);
```

Record widths range from 1 to 1,048,576 bytes and default to 4. `fields`
takes 1 to 63 fields of 1 byte or more, in records of up to 1,048,576
bytes, and defaults to one field of four bytes; blocks too small to pay for
a stream per field are compressed as `auto` would. Incomplete records or
`delta32` words cause an `ArgumentError`. Automatic selection
uses sampling to skip unlikely candidates. Explicit graphs can expand data.

Automatic selection tries Huffman or FSE on blocks of at least 4 KiB and
Zstandard on blocks of at least 256 bytes, when the cheaper candidates
shrink them less than 16 times, and keeps each only when it saves a
sixteenth, since they decode more slowly. FSE, which spends fractions of a
bit on frequent bytes, replaces Huffman when it saves a thirty-second.
Integers also go to Zstandard transposed, as differences, or both, or are
split into a stream per byte position, of the integers or of their
differences, each compressed on its own; the first 16 KiB of the block
decide which, and a split must win there by a sixteenth. Values whose
differences are as wide as they are, such as most floats, are split only
by byte position, in records of 2, 4 or 8 bytes as the first 4 KiB
suggest. Blocks of at least 4 KiB of 16, 32 or 64-bit integers that repeat
few values are also tokenized: their distinct values, sorted, and an index
into them for each integer, each stream compressed on its own, kept when
that saves a sixteenth over every other candidate. The first 8 KiB decide
the width. On text, `auto` then
writes what `OpenZLGraph.zstd` writes: Zstandard's output plus about 25
bytes of frame and checksums. Name `zstd` to skip the comparison. Meta's
C library also compresses text to about Zstandard's size; OpenZL's gains
come from structure, such as the numbers in the
[Quickstart](#-quickstart).

## 📏 Compatibility and limits

- Writes version 28 frames with one serial input and blocks up to 1 MiB.
  The encoder uses 32-bit size fields and accepts at most 4,294,967,294
  input bytes, subject to platform memory limits.
- Reads versions 8–28 for known-size, single-serial-input frames with as
  many standard transforms per block as the C library takes (19,999 from
  version 20): a chain over one stored stream, or graphs that join
  streams. Supported transforms include those above,
  constants, numeric and struct conversions in either byte order, ZigZag
  and delta up to 64 bits, range packing, division by a common divisor,
  sparse numbers, sentinel values, float deconstruction, merged sorted
  runs, LZ with muxed lengths, Field LZ, offset and length quantization,
  transpose, struct, bit and n-way splits, tokenization, flatpack,
  partitioning, PIVCO Huffman, and Huffman and FSE in the formats of every
  version. Meta's LZ, Huffman, PIVCO Huffman, FSE, default Field LZ,
  numeric transformer and partition bitpack graphs decode.
- Other graphs, including other transforms that split a stream, custom
  nodes, trained dictionaries, and multiple or typed frame inputs, are
  unsupported.
  Malformed or unsupported frames and trailing bytes raise
  `FormatException`.
- `OpenZLDecoder(maxOutputSize: 8 << 20)` limits output to 8 MiB. The
  default limit is 256 MiB. A decoded stream between transforms may exceed
  the remaining budget by 64 KiB, as a table of Huffman weights in a small
  block does. Choose a limit appropriate to your application.
- Each transform that writes bytes counts them plus 4 KiB, and the
  transforms of a frame may count at most eight times its output size plus
  64 KiB.
  Meta's C library writes each byte at most three times and this encoder at
  most six, in few large blocks, so the limit rejects only frames built to
  waste decoding time, which the C library would decode.
- `maxInputSize` limits the input of each conversion: the data to encode
  or the frame to decode. There is no limit by default.
- XXH3 header, block and content checksums are enabled by default. To omit
  them use `OpenZLCodec(checksum: false)`. The decoder always checks any
  checksums present. They detect corruption and do not authenticate data.

## 🔐 Security notes

- **Set an output limit that fits your application.** A frame of a few
  bytes can declare megabytes of output: a constant block expands to the
  size its header states. The decoder stops at `maxOutputSize`, 256 MiB by
  default; lower it for frames from outside.
- **Checksums detect corruption, not tampering.** Anyone can compute XXH3,
  so a forged frame passes verification. When the integrity of frames from
  an untrusted source matters, authenticate them, for example with an HMAC
  from [hashlib](https://pub.dev/packages/hashlib) or an AEAD cipher from
  [cipherlib](https://pub.dev/packages/cipherlib).
- **Limit untrusted streams.** The stream adapters buffer the whole input
  before they convert it. Set `maxInputSize`, and a stream fails at the
  chunk that passes it.
- **Keep secrets and attacker data in separate frames.** When a secret and
  data an attacker controls are compressed together, the frame size reveals
  the secret, as in the CRIME and BREACH attacks.
- **Buffers are not wiped.** openzl does not zero inputs, outputs or
  intermediate buffers; they stay in memory until the garbage collector
  reuses it.

[SECURITY.md](SECURITY.md) describes the security model and how to report a
vulnerability privately.

## 🧪 Testing and reliability

Expected frames come from Meta's C library, never from this package's own
output, so an encoder and decoder that agree only with each other cannot
pass.

- **Reference frames.** 108 frames written by
  [Meta OpenZL at eff3d2c8](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9),
  in 14 format versions from 8 to 28, on both sides of each version where
  the format changes, with and without checksums, decode to their original
  bytes, and the encoder reproduces 7 of them byte for byte.
- **Both directions against the C library.** The
  [interoperability check](#interoperability-check) regenerates every
  reference frame with the C library and has it decode 1224 frames from
  this encoder: every graph, at eight sizes from empty to just over 1 MiB,
  with 19 data patterns, records of three widths split into a stream per
  byte, and records of five layouts split into a stream per field. The
  decoder reads the C library's Huffman, FSE and PIVCO Huffman frames of
  1 MiB, which hold more than 64 transforms a block.
- **Corruption is rejected.** Every truncation and every single-bit flip of
  the checksummed reference frames raises `FormatException`, and the
  rejection tests match each error message in full.
- **Every platform.** The suite runs on the Dart VM and Node.js on Linux,
  macOS and Windows, with Dart 3.0.0 and the latest stable, and on Chrome
  as WebAssembly. It covers every line of `lib/`.
- **A consumer app.** `test_integration/` calls every public API element the
  way an application does.

You can reproduce the suite locally:

```sh
dart test              # the VM and Node.js
dart test -P wasm      # WebAssembly on Chrome
```

### Benchmarks

Run `dart run benchmark/benchmark.dart --quick --verify` for a local preview,
or `dart run benchmark/ratios.dart` for compression ratios alone. The
[benchmarking guide](guides/benchmarking.md) describes the inputs and the
other codecs. To refresh these
tables and [BENCHMARK.md](BENCHMARK.md) with a full native run, use
`sh scripts/benchmark.sh` or `scripts\benchmark.bat` on Windows.

<!-- file: BENCHMARK.md -->

Throughput uses **uncompressed MiB/s** in both directions. Each codec restores the original bytes before timing starts.

#### 1 · OpenZL graph speed

Each cell shows **encode / decode** for one 1 MiB block. Bold marks the highest throughput in each direction.

| Graph       |                Text |             Counters |              Random |
| :---------- | ------------------: | -------------------: | ------------------: |
| `auto`      |      684.8 / 2987.8 |      1296.7 / 1231.5 |      759.3 / 1943.9 |
| `store`     | **1468.2** / 2079.4 | **1506.0** / 1924.5† | **1587.0** / 1997.2 |
| `bitpack`   |       330.2 / 465.7 |  1480.7 / **2091.7** |     1564.8 / 1997.1 |
| `delta32`   |      1145.7 / 802.2 |       1169.7 / 656.9 |      1143.8 / 738.4 |
| `transpose` |       392.2 / 667.0 |        442.4 / 589.7 |       417.7 / 678.4 |
| `fields`    |  531.4 / **3059.9** |       853.0 / 1323.3 |      409.7 / 2064.7 |
| `lz4`       |     1092.2 / 3009.7 |       899.0 / 1468.6 |  754.6 / **2102.8** |
| `zstd`      |     1319.8 / 1783.3 |        251.9 / 455.6 |      589.7 / 1405.6 |

<details>
<summary>Default graph · encode / decode time per call by size</summary>

| Input |                Text |             Counters |               Random |
| :---- | ------------------: | -------------------: | -------------------: |
| 32 B  | 1.01 µs / 242.06 ns |  1.94 µs / 410.92 ns | 817.8 ns / 241.53 ns |
| 1 KiB | 2.93 µs / 804.07 ns |     3.84 µs / 1.5 µs |  3.31 µs / 996.14 ns |
| 1 MiB | 1.46 ms / 334.69 µs | 771.2 µs / 812.04 µs |  1.32 ms / 514.42 µs |

</details>

#### 2 · Compression ratio

Original size (1 MiB) divided by complete frame size. **Bold** marks the smallest frames. Values below 1× indicate expansion.

| Codec            |                   Text |               Counters |                     Random |
| :--------------- | ---------------------: | ---------------------: | -------------------------: |
| OpenZL auto      |      249.54× · 4,202 B |   **21845.33×** · 48 B | **0.99998×** · 1,048,600 B |
| OpenZL store     | 0.99998× · 1,048,600 B | 0.99998× · 1,048,600 B | **0.99998×** · 1,048,600 B |
| OpenZL bitpack   |      1.14× · 917,536 B | 0.99997× · 1,048,608 B |     0.99997× · 1,048,608 B |
| OpenZL delta32   | 0.99996× · 1,048,613 B |      15.99× · 65,578 B |     0.99996× · 1,048,613 B |
| OpenZL transpose |      240.33× · 4,363 B |      122.93× · 8,530 B |     0.99997× · 1,048,612 B |
| OpenZL fields    |      249.25× · 4,207 B |       19418.07× · 54 B | **0.99998×** · 1,048,600 B |
| OpenZL lz4       |      249.54× · 4,202 B | 0.99611× · 1,052,672 B |     0.99606× · 1,052,724 B |
| OpenZL zstd      |       5857.97× · 179 B |      1.51× · 693,264 B |     0.99994× · 1,048,636 B |
| Zstandard        |   **6853.44×** · 153 B |      1.51× · 693,237 B |     0.99997× · 1,048,609 B |
| gzip             |      334.47× · 3,135 B |      1.56× · 674,323 B |     0.99967× · 1,048,919 B |
| zlib             |      335.76× · 3,123 B |      1.56× · 674,311 B |     0.99968× · 1,048,907 B |

#### 3 · Codec throughput

Each codec receives the same 1 MiB input and decodes its own frame. Bars scale to the fastest codec for each input and direction.

| Input        | Codec       |        Encode (MiB/s) |        Decode (MiB/s) |
| :----------- | :---------- | --------------------: | --------------------: |
| **Text**     | OpenZL auto |      684.8 `█████▋··` | **2987.8** `████████` |
|              | Zstandard   |  **971.5** `████████` |      829.0 `██▎·····` |
|              | gzip        |      305.8 `██▌·····` |     1510.5 `████····` |
|              | zlib        |      305.1 `██▌·····` |     1596.8 `████▎···` |
| **Counters** | OpenZL auto | **1296.7** `████████` | **1231.5** `████████` |
|              | Zstandard   |      268.8 `█▋······` |      383.2 `██▌·····` |
|              | gzip        |       66.4 `▍·······` |      362.0 `██▍·····` |
|              | zlib        |       66.4 `▍·······` |      373.2 `██▍·····` |
| **Random**   | OpenZL auto |      759.3 `██████▋·` | **1943.9** `████████` |
|              | Zstandard   |  **910.3** `████████` |      985.5 `████····` |
|              | gzip        |       63.1 `▌·······` |     1387.1 `█████▊··` |
|              | zlib        |       62.6 `▌·······` |    1387.1† `█████▊··` |

**Inputs** · Repeated sensor text, consecutive little-endian 32-bit integers and pseudorandom bytes (seed 421).

**Settings** · OpenZL uses checksums and 4-byte records. Standalone Zstandard uses `archive` level 3 without a checksum. gzip and zlib use the `dart:io` defaults.

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT; peak memory 145 MiB

<!-- end BENCHMARK.md -->

### Interoperability check

The C program in `tool/` is only a test oracle, never a dependency. To check
both directions, build Meta OpenZL at the pinned revision with its pinned
Zstandard and LZ4 dependencies. On Linux, with `REF` pointing to the
reference checkout, run the following.

```sh
git -C "$REF" submodule update --init deps/lz4 deps/zstd
make -C "$REF" libopenzl.a
mkdir -p build
cc -I"$REF/include" -I"$REF/src" tool/reference.c "$REF/libopenzl.a" \
  "$REF/deps/zstd/lib/libzstd.a" "$REF/deps/lz4/lib/liblz4.a" -lm -o build/reference
dart run tool/check_reference.dart build/reference
```

It prints
`Verified 108 C fixtures, 3 C frames of 1 MiB and 1224 Dart frames.` The
three
arguments to the C program select a graph, frame version and checksum
flags, and it reads and writes hex. For example,
`echo 616263 | build/reference 0 28 3` writes the stored frame for `abc`
with both checksums. A graph of `-1` decodes a frame.

## 📄 License

BSD 3-Clause License. See the [LICENSE](LICENSE) file for details. Issues and
contributions are welcome at
[github.com/bitanon/openzl](https://github.com/bitanon/openzl).
