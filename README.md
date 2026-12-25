<h1 align="center">
  <img src="https://raw.githubusercontent.com/bitanon/openzl/main/brand/icon.png" width="128" alt="The OpenZL logo: a pink Z whose diagonal is pressed down to an amber dot"><br>
  OpenZL
</h1>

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
  <b>
    <a href="https://bitanon.dev/openzl/">Website</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/openzl/guides/">Guides</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/openzl/benchmarks/">Benchmarks</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/openzl/api/">API</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/openzl/changelog/">Changelog</a>
  </b>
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

`encodeParallel` writes the same frame in the background, its blocks spread
over isolates. Four of them, the default, encode 4 MiB or more about three
times as fast as `encode`:

```dart
final frame = await openzl.encodeParallel(bytes, isolates: 8);
```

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
on its own helps more: `auto` finds the fields of records of other widths
up to 64 bytes itself, and the `fields` graph takes the width of each field.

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

| `OpenZLGraph`    | What the encoder does                                                                                                                                                                                                                                                       |
| ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `auto` (default) | Compares candidate sizes including metadata. Tries constants, byte packing, 8/16/32/64-bit delta pipelines, LZ4, Huffman, FSE, Zstandard, integers split into a stream per byte, tokenized integers and records split into fields. Falls back to stored bytes on expansion. |
| `store`          | Frames the original bytes without compression.                                                                                                                                                                                                                              |
| `bitpack`        | Uses only the bits needed for the largest byte in the block.                                                                                                                                                                                                                |
| `delta32`        | Treats each four bytes as a little-endian integer. Packs ZigZag-encoded differences.                                                                                                                                                                                        |
| `transpose`      | Groups corresponding bytes of fixed-width records, then applies automatic selection to all groups, or to each group in a stream of its own.                                                                                                                                 |
| `fields`         | Splits fixed-width records into the fields `fields` describes, then applies automatic selection to each field in streams of its own.                                                                                                                                        |
| `lz4`            | Uses the standard LZ4 block transform.                                                                                                                                                                                                                                      |
| `zstd`           | Uses OpenZL's Zstandard transform at `level`, 3 by default.                                                                                                                                                                                                                 |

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
bit on frequent bytes, replaces Huffman when it saves a thirty-second. The
differences between bytes are coded the same way when that saves another
sixteenth, as in one channel of an image or in 8-bit sound.
Integers also go to Zstandard transposed, as differences, or both, or are
split into a stream per byte position, of the integers or of their
differences, each compressed on its own; the first 16 KiB of the block
decide which, and a split must win there by a sixteenth. Where LZ4 shrinks
the whole block more than its start, Zstandard is expected to do so too.
Values whose differences are as wide as they are, such as most floats, are
split only by byte position, in records of 2, 4 or 8 bytes as the first
4 KiB suggest. Blocks of at least 4 KiB of 16, 32 or 64-bit integers that
repeat few values are also tokenized: their distinct values, sorted, and an
index into them for each integer, each stream compressed on its own, kept
when that saves a sixteenth over every other candidate. The first 8 KiB
decide the width, or the first 64 KiB if those hold too many values. A block
of at least 4 KiB whose bytes repeat at a distance of 3, 5 to 7 or 9 to 64
bytes is split into the fields that a sample of such records suggests, each
planned on its own, when that saves a sixteenth. On text, `auto` then writes
what `OpenZLGraph.zstd` writes: Zstandard's output plus about 25 bytes of
frame and checksums. Name `zstd` to skip the comparison. Meta's C library
also compresses text to about Zstandard's size; OpenZL's gains come from
structure, such as the numbers in the [Quickstart](#-quickstart).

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
  reference frame with the C library and has it decode 1360 frames from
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

Each table measures 8 inputs of 1 MiB, from timestamps to random bytes. Speeds are **uncompressed MiB/s** in both directions, and every codec restores the original bytes before timing starts. The native rows call C libraries through FFI, for reference.

#### 1 · At a glance

OpenZL `auto` on each input, against the best ratio of the codecs besides OpenZL and against Zstandard 3, the pure-Dart Zstandard that OpenZL runs on its streams. **Bold** marks a win for OpenZL.

| Input      |  OpenZL ratio |       Best other ratio | Frame vs Zstandard 3 | Encode vs Zstandard 3 | Decode vs Zstandard 3 |
| :--------- | ------------: | ---------------------: | :------------------- | :-------------------- | :-------------------- |
| Timestamps |        **4×** |   2.54× (Zstandard 19) | **1.58× smaller**    | **1.42× faster**      | **2.8× faster**       |
| Counters   | **21845.33×** |          9.76× (bzip2) | **14442× smaller**   | **4.6× faster**       | **3.5× faster**       |
| Codes      |     **3.72×** |          3.66× (bzip2) | **1.96× smaller**    | 1.54× slower          | **1.27× faster**      |
| Readings   |     **9.13×** |          7.34× (bzip2) | **2.5× smaller**     | 3.2× slower           | about the same        |
| Records    |     **5.04×** |   2.43× (Zstandard 19) | **2.6× smaller**     | 1.56× slower          | **1.11× faster**      |
| Weights    |      **1.2×** |    1.08× (Zstandard 1) | **1.11× smaller**    | 3.2× slower           | about the same        |
| Logs       |         4.23× |          7.21× (bzip2) | same size            | 1.56× slower          | **1.29× faster**      |
| Random     |      0.99998× | 1× (Brotli 5 · native) | same size            | 1.06× slower          | **2.3× faster**       |

- Smaller frames than any codec besides OpenZL on 6 of 8 inputs, and smaller than Zstandard 3 on 6.
- Encodes faster than Zstandard 3 on 2 of 8 inputs and slower on 6; decodes faster on 6 and slower on 0.

#### 2 · Compression ratio

Original size divided by complete frame size, headers and checksums included. **Bold** marks the smallest frame of each input. Values below 1× mean the frame is larger than the input.

| Codec                     | Timestamps |      Counters |     Codes |  Readings |   Records |  Weights |      Logs |   Random |
| :------------------------ | ---------: | ------------: | --------: | --------: | --------: | -------: | --------: | -------: |
| OpenZL auto               |         4× |     21845.33× |     3.72× |     9.13× |     5.04× |     1.2× |     4.23× | 0.99998× |
| OpenZL auto · level 1     |         4× |     21845.33× |     3.72× |     9.11× |     5.03× |     1.2× |     4.29× | 0.99998× |
| OpenZL auto · level 9     |         4× |     21845.33× |     3.72× |     9.13× |     5.04× |     1.2× |     4.95× | 0.99998× |
| OpenZL auto · level 19    |         4× |     21845.33× |     3.72× | **9.13×** |     4.99× |     1.2× |     5.96× | 0.99998× |
| OpenZL auto · no checksum |     **4×** | **26886.56×** | **3.72×** |     9.13× |     5.04× | **1.2×** |     4.23× | 0.99999× |
| OpenZL store              |   0.99998× |      0.99998× |  0.99998× |  0.99998× |  0.99998× | 0.99998× |  0.99998× | 0.99998× |
| OpenZL bitpack            |   0.99997× |      0.99997× |  0.99997× |  0.99997× |  0.99997× | 0.99997× |     1.14× | 0.99997× |
| OpenZL delta32            |   0.99996× |        15.99× |     1.07× |        2× |  0.99996× | 0.99996× |  0.99996× | 0.99996× |
| OpenZL transpose          |      3.76× |       122.93× |      1.2× |     3.16× |     4.51× |     1.2× |     4.23× | 0.99997× |
| OpenZL fields             |         4× |     19418.07× |     3.72× |     9.13× | **5.05×** |     1.2× |     4.23× | 0.99998× |
| OpenZL lz4                |      1.32× |      0.99611× |     1.34× |     1.47× |     1.39× | 0.99606× |     2.61× | 0.99606× |
| OpenZL zstd               |      2.54× |         1.51× |     1.89× |     3.61× |      1.9× |    1.08× |     4.23× | 0.99994× |
| Zstandard 1               |      1.76× |         1.55× |     1.13× |     3.21× |     1.95× |    1.08× |     4.29× | 0.99997× |
| Zstandard 3               |      2.54× |         1.51× |      1.9× |      3.6× |      1.9× |    1.08× |     4.23× | 0.99997× |
| Zstandard 19              |      2.54× |         4.63× |     2.73× |     4.41× |     2.43× |    1.08× |     5.96× | 0.99997× |
| Brotli 5                  |      1.94× |         1.51× |     2.51× |     3.36× |     1.75× |    1.08× |     4.06× | 0.99998× |
| LZ4                       |      1.32× |      0.99999× |  0.99999× |  0.99999× |     1.25× | 0.99999× |     2.62× | 0.99999× |
| zlib                      |      2.11× |         2.89× |     2.53× |     3.92× |     2.09× |    1.08× |     4.66× | 0.99969× |
| bzip2                     |      1.51× |         9.76× |     3.66× |     7.34× |     2.05× |    1.05× | **7.21×** | 0.99545× |
| Zstandard 3 · native      |      2.54× |         1.51× |      1.9× |     3.58× |      1.9× |    1.08× |     4.22× | 0.99997× |
| Brotli 5 · native         |       2.5× |         3.54× |     2.36× |     3.94× |     2.42× |    1.08× |     4.75× |   **1×** |
| LZ4 · native              |      1.31× |      0.99993× |     1.06× |     2.15× |     1.37× | 0.99993× |     2.68× | 0.99993× |
| zlib · native             |       2.1× |         1.56× |     2.49× |     3.88× |     1.87× |    1.08× |     4.73× | 0.99968× |

<details>
<summary>Frame sizes in bytes</summary>

| Codec                     | Timestamps |  Counters |     Codes |  Readings |   Records |   Weights |      Logs |    Random |
| :------------------------ | ---------: | --------: | --------: | --------: | --------: | --------: | --------: | --------: |
| OpenZL auto               |    262,197 |        48 |   281,626 |   114,855 |   208,250 |   875,375 |   247,948 | 1,048,600 |
| OpenZL auto · level 1     |    262,197 |        48 |   281,626 |   115,050 |   208,393 |   875,375 |   244,584 | 1,048,600 |
| OpenZL auto · level 9     |    262,197 |        48 |   281,626 |   114,798 |   208,027 |   875,375 |   211,844 | 1,048,600 |
| OpenZL auto · level 19    |    262,197 |        48 |   281,626 |   114,794 |   210,216 |   875,375 |   175,853 | 1,048,600 |
| OpenZL auto · no checksum |    262,188 |        39 |   281,617 |   114,846 |   208,241 |   875,366 |   247,939 | 1,048,591 |
| OpenZL store              |  1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 | 1,048,600 |
| OpenZL bitpack            |  1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 | 1,048,608 |   917,536 | 1,048,608 |
| OpenZL delta32            |  1,048,613 |    65,578 |   983,078 |   524,327 | 1,048,613 | 1,048,613 | 1,048,613 | 1,048,613 |
| OpenZL transpose          |    278,762 |     8,530 |   870,432 |   332,059 |   232,606 |   875,375 |   247,956 | 1,048,612 |
| OpenZL fields             |    262,203 |        54 |   281,635 |   114,862 |   207,559 |   875,380 |   247,953 | 1,048,600 |
| OpenZL lz4                |    793,976 | 1,052,672 |   784,139 |   714,248 |   753,772 | 1,052,724 |   401,050 | 1,052,724 |
| OpenZL zstd               |    413,636 |   693,264 |   555,315 |   290,679 |   550,594 |   971,437 |   247,948 | 1,048,636 |
| Zstandard 1               |    596,767 |   677,594 |   924,295 |   326,954 |   538,483 |   970,547 |   244,556 | 1,048,609 |
| Zstandard 3               |    413,352 |   693,237 |   553,121 |   291,283 |   550,567 |   970,677 |   247,921 | 1,048,609 |
| Zstandard 19              |    412,649 |   226,531 |   384,238 |   237,988 |   432,263 |   971,218 |   175,826 | 1,048,609 |
| Brotli 5                  |    540,543 |   692,681 |   417,243 |   311,784 |   597,673 |   970,629 |   258,501 | 1,048,602 |
| LZ4                       |    795,664 | 1,048,591 | 1,048,591 | 1,048,591 |   841,145 | 1,048,591 |   400,406 | 1,048,591 |
| zlib                      |    497,965 |   362,577 |   413,790 |   267,181 |   500,891 |   972,623 |   225,230 | 1,048,902 |
| bzip2                     |    694,346 |   107,388 |   286,156 |   142,903 |   511,556 |   996,178 |   145,518 | 1,053,368 |
| Zstandard 3 · native      |    413,179 |   693,237 |   552,892 |   293,017 |   550,567 |   970,547 |   248,205 | 1,048,609 |
| Brotli 5 · native         |    418,817 |   296,393 |   443,874 |   266,202 |   433,296 |   970,573 |   220,898 | 1,048,581 |
| LZ4 · native              |    799,698 | 1,048,651 |   985,963 |   487,130 |   767,349 | 1,048,651 |   391,237 | 1,048,651 |
| zlib · native             |    498,180 |   674,311 |   421,812 |   270,087 |   560,170 |   971,751 |   221,910 | 1,048,907 |

</details>

#### 3 · Encode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |     Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: |
| OpenZL auto               |      111.1 |     1145.1 |       47.9 |       38.2 |       43.5 |       92.5 |       88.3 |      694.5 |
| OpenZL auto · level 1     |      113.4 |     1101.2 |       49.5 |       58.5 |       45.6 |       95.2 |      106.4 |      678.2 |
| OpenZL auto · level 9     |       87.9 |     1135.6 |       28.0 |       24.7 |       22.6 |       84.2 |       22.3 |      685.9 |
| OpenZL auto · level 19    |       43.4 |     1131.3 |       4.58 |       4.57 |       6.15 |       48.9 |       2.76 |      678.8 |
| OpenZL auto · no checksum |      113.4 |     1305.6 |       48.7 |       38.6 |       43.6 |       94.8 |       88.7 |      814.0 |
| OpenZL store              | **1402.6** | **1498.7** | **1537.8** |     1485.8 | **1484.1** | **1503.1** | **1514.4** | **1515.0** |
| OpenZL bitpack            |     1355.9 |     1473.0 |     1493.9 | **1496.5** |     1412.1 |     1445.3 |      328.0 |     1483.0 |
| OpenZL delta32            |      977.7 |     1132.2 |      432.8 |      655.9 |     1021.8 |     1056.5 |     1053.9 |    1077.8† |
| OpenZL transpose          |      127.2 |      443.5 |       85.7 |       53.7 |       54.1 |      133.9 |       81.1 |      418.0 |
| OpenZL fields             |      110.5 |      782.8 |       47.8 |       38.6 |       50.5 |       86.7 |       80.9 |      305.2 |
| OpenZL lz4                |      158.7 |      815.4 |      276.8 |      258.2 |      140.4 |      743.8 |      245.3 |      733.0 |
| OpenZL zstd               |       79.1 |      246.2 |       69.4 |      123.8 |       66.5 |      216.0 |      146.0 |      567.3 |
| Zstandard 1               |      139.3 |      331.5 |      156.5 |      156.1 |      142.5 |      352.7 |      201.9 |     1128.7 |
| Zstandard 3               |       78.3 |      247.5 |       73.6 |      121.2 |       67.7 |      292.1 |      138.1 |      734.9 |
| Zstandard 19              |       3.44 |       3.42 |       3.16 |       3.30 |       3.21 |       5.70 |       2.52 |      5.91† |
| Brotli 5                  |       35.3 |       29.5 |       44.5 |       51.4 |       33.6 |       25.6 |       55.6 |       29.5 |
| LZ4                       |      122.3 |      845.8 |      895.5 |     1017.7 |      217.6 |      884.8 |      177.8 |      866.9 |
| zlib                      |       10.6 |       7.91 |       15.0 |       26.5 |       11.2 |       16.4 |       26.9 |       25.9 |
| bzip2                     |       6.24 |       5.58 |       11.0 |       13.8 |       6.72 |       5.18 |       10.8 |       4.89 |
| Zstandard 3 · native      |      178.2 |      520.3 |      140.1 |      230.8 |      141.1 |      601.2 |      259.6 |     965.9† |
| Brotli 5 · native         |       34.4 |       25.7 |       35.0 |       51.5 |       28.8 |      128.2 |       51.0 |      237.9 |
| LZ4 · native              |      539.1 |     1020.7 |      548.6 |      534.4 |      575.7 |     1143.9 |      640.4 |     1113.4 |
| zlib · native             |       24.7 |       63.4 |       33.3 |       67.4 |       32.3 |       52.9 |       54.7 |       62.2 |

#### 4 · Decode speed (MiB/s)

Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest pure-Dart codec of each input.

| Codec                     | Timestamps |   Counters |      Codes |   Readings |    Records |    Weights |       Logs |      Random |
| :------------------------ | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ---------: | ----------: |
| OpenZL auto               |      896.6 |     1384.6 |      399.9 |      364.7 |      360.0 |      372.3 |      523.0 |      1979.7 |
| OpenZL auto · level 1     |      908.6 |     1379.8 |      397.4 |      388.3 |      362.6 |      369.8 |      559.9 |     1985.2† |
| OpenZL auto · level 9     |      891.8 |     1372.9 |      398.5 |      366.7 |      381.6 |      362.2 |      624.1 |      2008.4 |
| OpenZL auto · level 19    |      897.9 |     1412.7 |      397.0 |      370.5 |      341.1 |      368.4 |      734.6 |      2061.6 |
| OpenZL auto · no checksum |     1007.9 |     1657.4 |      424.1 |      386.9 |      381.9 |      396.3 |      590.3 | **4194.6†** |
| OpenZL store              |     1907.0 | **2136.4** |     2107.2 |     2097.8 |     2078.1 |     2081.5 | **2114.2** |      2032.9 |
| OpenZL bitpack            | **1982.3** |     2110.3 | **2209.5** | **2166.6** | **2084.0** |     2156.8 |      494.2 |      2057.6 |
| OpenZL delta32            |      690.5 |      666.2 |      333.0 |      529.8 |      789.9 |      760.5 |      775.5 |       739.2 |
| OpenZL transpose          |      346.1 |      652.0 |      222.3 |      225.4 |      481.6 |      362.7 |      289.0 |       552.5 |
| OpenZL fields             |      902.0 |     1360.2 |      396.5 |      368.5 |      414.1 |      375.3 |      532.8 |      2059.7 |
| OpenZL lz4                |      135.3 |     1581.2 |      240.4 |      154.3 |      339.5 | **2224.6** |      428.4 |     2014.6† |
| OpenZL zstd               |      371.3 |      473.5 |      361.2 |      403.9 |      390.7 |      421.9 |      526.7 |     1303.9† |
| Zstandard 1               |      316.1 |      429.9 |      385.2 |      388.6 |      365.5 |      435.9 |      486.4 |     1141.5† |
| Zstandard 3               |      319.1 |      393.3 |      315.8 |      362.8 |      324.7 |      390.4 |      406.9 |      866.5† |
| Zstandard 19              |      324.0 |      169.8 |      230.5 |      334.6 |      264.0 |      359.3 |      501.0 |      876.9† |
| Brotli 5                  |      183.6 |      241.7 |      151.9 |      164.8 |      156.4 |      166.8 |      250.4 |     3236.1† |
| LZ4                       |       78.0 |    1050.6† |    1030.5† |    1027.2† |      212.7 |    1050.6† |      229.0 |      937.7† |
| zlib                      |       89.7 |       61.4 |      135.4 |      183.2 |      109.4 |      117.1 |      258.9 |     1999.4† |
| bzip2                     |       12.9 |       20.5 |       24.9 |       30.7 |       15.6 |       10.4 |       30.8 |        9.99 |
| Zstandard 3 · native      |      390.1 |      732.6 |      448.4 |      500.0 |      510.3 |      597.7 |      562.1 |     1345.2† |
| Brotli 5 · native         |      439.2 |      350.5 |      304.6 |      448.7 |      270.4 |      184.7 |      578.9 |     1476.3† |
| LZ4 · native              |      694.8 |     1603.3 |    1317.1† |     1299.9 |     1303.5 |     1736.5 |     1389.4 |     1561.2† |
| zlib · native             |      425.6 |      369.7 |      509.0 |      671.2 |      441.2 |      340.8 |      694.4 |     1239.3† |

#### 5 · Small inputs: compression ratio

The first 1 KiB and 32 B of each input. **Bold** marks the smallest frame.

| Size  | Codec                | Timestamps |   Counters |     Codes |   Readings |   Records |   Weights |      Logs |       Random |
| :---- | :------------------- | ---------: | ---------: | --------: | ---------: | --------: | --------: | --------: | -----------: |
| 1 KiB | OpenZL auto          |  **3.34×** | **22.26×** | **1.04×** |  **2.45×** | **1.61×** |    0.979× |     2.59× |       0.979× |
|       | Zstandard 3          |      2.32× |      2.46× |  0.99129× |      2.38× |     1.58× | **1.02×** | **2.78×** | **0.99129×** |
|       | Zstandard 3 · native |       2.3× |      2.44× |    0.988× |      2.36× |     1.57× |     1.02× |     2.75× |       0.988× |
| 32 B  | OpenZL auto          |     0.615× |   **0.8×** |    0.615× |     0.627× |    0.615× |    0.615× |    0.615× |       0.615× |
|       | Zstandard 3          |  **0.78×** |      0.78× | **0.78×** | **0.865×** | **0.78×** | **0.78×** | **0.78×** |    **0.78×** |
|       | Zstandard 3 · native |     0.727× |     0.727× |    0.727× |       0.8× |    0.727× |    0.727× |    0.727× |       0.727× |

#### 6 · Small inputs: encode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |    Counters |        Codes |     Readings |       Records |     Weights |        Logs |        Random |
| :---- | :------------------- | ------------: | ----------: | -----------: | -----------: | ------------: | ----------: | ----------: | ------------: |
| 1 KiB | OpenZL auto          |  **29.41 µs** | **3.92 µs** | **38.86 µs** | **35.44 µs** |  **35.71 µs** | **3.51 µs** | **30.8 µs** |   **3.51 µs** |
|       | Zstandard 3          |     596.42 µs |   595.46 µs |    614.23 µs |    619.46 µs |     623.14 µs |   591.64 µs |   584.24 µs |     579.12 µs |
|       | Zstandard 3 · native |     183.84 µs |    179.7 µs |    183.82 µs |    186.58 µs |     196.78 µs |   181.11 µs |   184.78 µs |     177.61 µs |
| 32 B  | OpenZL auto          | **853.97 ns** |    **2 µs** |  **1.32 µs** |  **1.36 µs** | **834.51 ns** |  **833 ns** | **1.94 µs** | **847.89 ns** |
|       | Zstandard 3          |      547.6 µs |   564.51 µs |    624.95 µs |    570.71 µs |     566.47 µs |   563.87 µs |   568.02 µs |     565.71 µs |
|       | Zstandard 3 · native |     177.64 µs |   179.37 µs |    189.59 µs |    182.59 µs |     175.22 µs |   173.21 µs |   178.91 µs |     181.91 µs |

#### 7 · Small inputs: decode time

Time per call. **Bold** marks the fastest pure-Dart codec.

| Size  | Codec                |    Timestamps |      Counters |         Codes |      Readings |       Records |       Weights |          Logs |        Random |
| :---- | :------------------- | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: | ------------: |
| 1 KiB | OpenZL auto          |   **1.82 µs** |   **1.53 µs** |   **2.87 µs** |  **10.34 µs** |   **9.96 µs** |   **1.04 µs** |   **6.92 µs** |   **1.04 µs** |
|       | Zstandard 3          |      44.34 µs |      46.23 µs |     37.77 µs† |     49.59 µs† |      49.71 µs |      46.92 µs |      45.46 µs |      37.09 µs |
|       | Zstandard 3 · native |      12.27 µs |      13.11 µs |      10.91 µs |     14.88 µs† |      14.16 µs |      12.67 µs |      12.74 µs |      10.12 µs |
| 32 B  | OpenZL auto          | **244.42 ns** | **470.41 ns** | **254.27 ns** | **822.72 ns** | **242.22 ns** | **242.05 ns** | **243.02 ns** | **271.32 ns** |
|       | Zstandard 3          |       37.5 µs |     41.99 µs† |     39.95 µs† |     41.45 µs† |      37.32 µs |      37.17 µs |      36.99 µs |      39.03 µs |
|       | Zstandard 3 · native |       9.21 µs |     10.73 µs† |     10.32 µs† |       9.75 µs |       9.36 µs |       9.47 µs |       9.85 µs |      10.24 µs |

**Inputs** · Each input comes from seed 421. Timestamps: 64-bit microsecond times about a second apart; Counters: consecutive 32-bit integers; Codes: 300 distinct 32-bit codes in random order; Readings: a float32 sensor walk in steps of 0.01; Records: 16-byte rows of an ID, a time, a kind, flags and a float32 value; Weights: normally distributed float32 weights; Logs: web server access log lines; Random: random bytes.

**Settings** · OpenZL writes checksums and compresses at level 3 unless a row says otherwise; `transpose` and `fields` get each input's record layout. Zstandard writes no checksum, and the other codecs use their defaults.

**Codecs** · Zstandard, zlib and bzip2 come from `archive`, Brotli from `brotli_fast` and LZ4 from `dart_lz4`, all in pure Dart. The native rows call C through `es_compression`, and zlib through `dart:io`.

- **archive** : https://pub.dev/packages/archive
- **brotli_fast** : https://pub.dev/packages/brotli_fast
- **dart_lz4** : https://pub.dev/packages/dart_lz4
- **es_compression** : https://pub.dev/packages/es_compression

† Batch variation exceeded 10%. Treat these timings as approximate.

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.4 (stable) (Tue Dec 15 00:00:34 2026 -0800) on "windows_x64", AOT; peak memory 326 MiB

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
`Verified 108 C fixtures, 3 C frames of 1 MiB and 1360 Dart frames.` The
three
arguments to the C program select a graph, frame version and checksum
flags, and it reads and writes hex. For example,
`echo 616263 | build/reference 0 28 3` writes the stored frame for `abc`
with both checksums. A graph of `-1` decodes a frame.

## 📖 References

This package is an independent Dart implementation of
[Meta OpenZL](https://github.com/meta/openzl) ([openzl.org](https://openzl.org)),
written from its sources at revision
[eff3d2c8](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9).
It is not affiliated with or endorsed by Meta.

- **Frame format:**
  [`src/openzl/common/wire_format.h`](https://github.com/meta/openzl/blob/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/common/wire_format.h)
  defines the frame and block headers, the format versions, the transform
  IDs and the checksums.
- **Transforms and graphs:**
  [`src/openzl/codecs/decoder_registry.c`](https://github.com/meta/openzl/blob/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/codecs/decoder_registry.c)
  registers each transform with the format versions that carry it, and the
  codecs under
  [`src/openzl/codecs/`](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/codecs)
  give each one's header, streams and output.
- **Entropy coding:** Huffman and FSE tables and streams follow
  [Zstandard](https://github.com/facebook/zstd), as
  [RFC 8878](https://www.rfc-editor.org/rfc/rfc8878) describes them, and
  the LZ4 transform writes the
  [LZ4 block format](https://github.com/lz4/lz4/blob/dev/doc/lz4_Block_format.md).
- **Test oracle:** Meta's C library at the same revision writes the
  reference frames and decodes this encoder's output; see
  [testing](#-testing-and-reliability).

Zstandard compression comes from [archive](https://pub.dev/packages/archive)
and XXH3 from [hashlib](https://pub.dev/packages/hashlib).

## 📄 License

BSD 3-Clause License. See the [LICENSE](LICENSE) file for details. Issues and
contributions are welcome at
[github.com/bitanon/openzl](https://github.com/bitanon/openzl).
