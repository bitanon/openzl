<h1 align="center">openzl</h1>

<p align="center">
  <b>Pure Dart OpenZL compression for bytes and structured binary data.</b>
</p>

<p align="center">
  Automatic selection &middot; Constants &middot; Bit packing &middot; Delta + ZigZag &middot; Record transposition &middot; LZ4 &middot; Zstandard &middot; XXH3 checksums &middot; Streams &middot; Frame versions 8–28
</p>

<p align="center">
  <a href="https://pub.dev/packages/openzl"><img src="https://img.shields.io/pub/v/openzl?label=pub" alt="package version"></a>
  <a href="https://dart.dev/resources/whats-new"><img src="https://img.shields.io/badge/dart-%3E%3D%203.13.5-0175C2?logo=dart&amp;logoColor=white" alt="dart support"></a>
  <a href="https://pub.dev/packages/openzl/score"><img src="https://img.shields.io/pub/likes/openzl?logo=dart" alt="likes"></a>
  <a href="https://pub.dev/packages/openzl/score"><img src="https://img.shields.io/pub/points/openzl?logo=dart&amp;color=teal" alt="pub points"></a>
  <a href="https://codecov.io/gh/bitanon/openzl"><img src="https://codecov.io/gh/bitanon/openzl/graph/badge.svg" alt="codecov"></a>
  <a href="https://github.com/bitanon/openzl/actions/workflows/test.yml"><img src="https://github.com/bitanon/openzl/actions/workflows/test.yml/badge.svg?branch=main" alt="test"></a>
</p>

<p align="center">
  Guides and API reference: <a href="https://bitanon.dev/openzl/"><b>bitanon.dev/openzl</b></a>
</p>

A pure Dart encoder and decoder for a subset of the
[OpenZL frame format](https://github.com/meta/openzl/blob/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/common/wire_format.h),
from Meta's format-aware compression framework. Frames written here decode
with Meta's C library, and the C library's frames in the supported graphs
decode here. It runs on the Dart VM, Flutter and the web, with no native
OpenZL library or build step. Its only dependencies are
[hashlib](https://pub.dev/packages/hashlib), for XXH3 checksums, and
[zstd_neo](https://pub.dev/packages/zstd_neo), for the Zstandard transform.

## ✨ Highlights

|     | Feature                            | What you get                                                                                                                                                                                                         |
| :-: | ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 🧬  | **Format-aware graphs**            | Automatic selection weighs constants, bit packing, 8, 16 and 32-bit delta pipelines and LZ4 for each 1 MiB block, and keeps the smallest, metadata included. Explicit graphs add record transposition and Zstandard. |
| 🤝  | **Interoperable with Meta OpenZL** | Checked in both directions against Meta's C library at a pinned revision: its frames decode here, and it decodes the frames written here. See [testing](#-testing-and-reliability).                                  |
| 🛡️  | **Bounded decoding**               | Lengths are checked before anything is allocated, the output stays within `maxOutputSize`, transform work stays in proportion to the output, and corrupt or unsupported frames raise `FormatException`.              |
| ✅  | **Checksummed**                    | XXH3 checksums of the header, each compressed block and the content are written by default, and always verified when a frame carries them.                                                                           |
| 🌍  | **Runs on every platform**         | Pure Dart with no FFI or native build, so the same code runs on the VM, Flutter mobile and desktop, and the web (dart2js and dart2wasm).                                                                             |
| 🔌  | **A `dart:convert` codec**         | `OpenZLCodec` is a standard `Codec`: fuse it with `utf8`, or transform a file stream with `openzl.encoder` and `openzl.decoder`.                                                                                     |

## 📦 Install

```sh
dart pub add openzl
```

It needs Dart 3.13.5 or later. One import brings in the codec, its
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

  final percent = 100 * frame.length / input.length;
  print('${input.length} bytes => ${frame.length} bytes >>> $percent%');
  print('${restored.length} bytes restored');
}
```

It prints:

```text
4000 bytes => 46 bytes ~ 1.15%
4000 bytes restored
```

Zstandard alone makes these bytes larger, 4,010 bytes: it looks for
repeated byte strings, and no value repeats. OpenZL reads the bytes as
32-bit integers and stores the step between them. The program is also in
the [example](https://github.com/bitanon/openzl/tree/main/example) folder.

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
  checksum: false, // omit the XXH3 checksums
  maxOutputSize: 8 << 20, // decode at most 8 MiB
  maxInputSize: 64 << 20, // take at most 64 MiB of data or frame
);
```

## 🧬 Supported graphs

OpenZL records the transforms of each block in the frame, so
`openzl.decode(frame)` reads a frame whatever options wrote it.

| `OpenZLGraph`    | What the encoder does                                                                                                                                     |
| ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `auto` (default) | Compares candidate sizes including metadata. Tries constants, byte packing, 8/16/32-bit delta pipelines and LZ4. Falls back to stored bytes on expansion. |
| `store`          | Frames the original bytes without compression.                                                                                                            |
| `bitpack`        | Uses only the bits needed for the largest byte in the block.                                                                                              |
| `delta32`        | Treats each four bytes as a little-endian integer. Packs ZigZag-encoded differences.                                                                      |
| `transpose`      | Groups corresponding bytes of fixed-width records, then applies automatic selection.                                                                      |
| `lz4`            | Uses the standard LZ4 block transform.                                                                                                                    |
| `zstd`           | Uses OpenZL's Zstandard transform at level 3.                                                                                                             |

For example, to compress a list of interleaved RGB samples, set the record
width to three. Each block will group red, green and blue bytes separately.

```dart
const rgb = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
final frame = rgb.encode([12, 35, 70, 12, 36, 71, 12, 37, 72]);
final pixels = openzl.decode(frame);
```

Record widths range from 1 to 1,048,576 bytes and default to 4. Incomplete
records or `delta32` words cause an `ArgumentError`. Automatic selection
uses sampling to skip unlikely candidates. Explicit graphs can expand data.

Automatic selection does not try Zstandard, which is slower, so on text it
picks LZ4. For text and other data without fixed-width numbers,
`OpenZLGraph.zstd` writes frames about a third smaller, and half on
repetitive logs: Zstandard's output plus about 25 bytes of frame and
checksums. Meta's C library also compresses such data to about Zstandard's
size; OpenZL's gains come from structure, such as the numbers in the
[Quickstart](#-quickstart).

## 📏 Compatibility and limits

- Writes version 28 frames with one serial input and blocks up to 1 MiB.
  The encoder uses 32-bit size fields and accepts at most 4,294,967,294
  input bytes, subject to platform memory limits.
- Reads versions 8–28 for known-size, single-serial-input frames with one
  stored stream per block and at most 64 linear standard transforms.
  Supported transforms include those above, constants, little-endian
  numeric and struct conversions, and ZigZag and delta up to 32 bits.
- Other graphs, including branching graphs, entropy-only codecs, custom
  nodes, trained dictionaries, and multiple or typed frame inputs, are
  unsupported. Malformed or unsupported frames and trailing bytes raise
  `FormatException`.
- `OpenZLDecoder(maxOutputSize: 8 << 20)` limits output to 8 MiB. The
  default limit is 256 MiB. Intermediate decoded streams must fit the
  remaining output budget. Choose a limit appropriate to your application.
- Each transform that writes bytes counts them plus 4 KiB, and the
  transforms of a frame may count at most eight times its output size plus
  64 KiB.
  Meta's C library writes each byte at most three times and this encoder at
  most four, in few large blocks, so the limit rejects only frames built to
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

- **Reference frames.** 27 frames written by
  [Meta OpenZL at eff3d2c8](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9),
  in 14 format versions from 8 to 28, on both sides of each version where
  the format changes, with and without checksums, decode to their original
  bytes, and the encoder reproduces 7 of them byte for byte.
- **Both directions against the C library.** The
  [interoperability check](#interoperability-check) regenerates every
  reference frame with the C library and has it decode 336 frames from this
  encoder: every graph, at eight sizes from empty to just over 1 MiB, with
  six data patterns.
- **Corruption is rejected.** Every truncation and every single-bit flip of
  the checksummed reference frames raises `FormatException`, and the
  rejection tests match each error message in full.
- **Every platform.** The suite runs on the Dart VM and Node.js on Linux,
  macOS and Windows, with Dart 3.13.5 and the latest stable, and on Chrome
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
or `dart run benchmark/ratios.dart` for frame sizes alone. To refresh these
tables and [BENCHMARK.md](BENCHMARK.md) with a full native run, use
`sh scripts/benchmark.sh` or `scripts\benchmark.bat` on Windows.

<!-- file: BENCHMARK.md -->
<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / text 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>181 Mbps</b> ±2.8% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / text 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>1.32 Gbps</b> ±0.6% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / counters 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>70.22 Mbps</b> ±0.2% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / counters 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>557 Mbps</b> ±1.3% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / random 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>273 Mbps</b> ±1% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / random 32</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>1.31 Gbps</b> ±1% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / text 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>2.37 Gbps</b> ±0.8% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / text 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>9.64 Gbps</b> ±0.8% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / counters 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>676 Mbps</b> ±2.2% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / counters 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>3.94 Gbps</b> ±0.3% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / random 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>2.37 Gbps</b> ±0.9% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / random 1024</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>7.73 Gbps</b> ±0.5% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / text 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>4.17 Gbps</b> ±0.5% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / text 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>22.05 Gbps</b> ±2.4% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / counters 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>1.83 Gbps</b> ±1.3% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / counters 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>6.29 Gbps</b> ±1.1% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Encode / random 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>5.72 Gbps</b> ±0.7% &#127775;</small></td>
  </tr>
</tbody>
</table>

<table>
<thead>
  <tr>
    <th>Benchmark</th>
    <th>Variant</th>
    <th>Throughput</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td>Decode / random 1048576</td>
    <td>openzl</td>
    <td><code>████████████████</code> <br> <small><b>14.38 Gbps</b> ±1.4% &#127775;</small></td>
  </tr>
</tbody>
</table>

> Measured on 16 logical processors; windows "Windows 10 Pro for Workstations" 10.0 (Build 19045); Dart 3.14.3 (stable) (Tue Dec 8 00:01:08 2026 -0800) on "windows_x64", AOT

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

It prints `Verified 27 C fixtures and 336 Dart frames.` The three arguments
to the C program select a graph, frame version and checksum flags, and it
reads and writes hex. For example, `echo 616263 | build/reference 0 28 3`
writes the stored frame for `abc` with both checksums. A graph of `-1`
decodes a frame.

## 📄 License

BSD 3-Clause License. See the [LICENSE](LICENSE) file for details. Issues and
contributions are welcome at
[github.com/bitanon/openzl](https://github.com/bitanon/openzl).
