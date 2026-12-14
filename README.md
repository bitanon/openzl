# OpenZL for Dart

A pure Dart encoder and decoder for a subset of the [OpenZL frame format](https://github.com/meta/openzl/blob/eff3d2c8db854108e8b5b6ce178a41640740f3c9/src/openzl/common/wire_format.h).
It runs on the Dart VM, JavaScript and WebAssembly. No native OpenZL library
or build step is required.

## Use it

With Dart 3.13.5 or later, add this checkout to your app's pubspec.

```yaml
dependencies:
  openzl:
    path: ../openzl
```

```dart
import 'dart:convert';
import 'package:openzl/openzl.dart';

void main() {
  final bytes = utf8.encode('sensor=7 reading=42\n' * 1000);
  final frame = openzl.encode(bytes);
  final restored = openzl.decode(frame);
  print('${bytes.length} bytes compressed to ${frame.length} bytes');
  print(utf8.decode(restored).split('\n').first);
}
```

Both methods accept a `List<int>` of bytes and return a `Uint8List`. Passing
a `Uint8List` avoids the input copy. Each call produces or consumes one
complete frame. The `dart:convert` stream adapters buffer input until close.

## Choose a graph

OpenZL records the sequence of transforms in each block. You can decode with
`openzl.decode(frame)` regardless of the encoding options.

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

## Compatibility and limits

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
- XXH3 header, block and content checksums are enabled by default. To omit
  them use `OpenZLCodec(checksum: false)`. The decoder always checks any
  checksums present. They detect corruption and do not authenticate data.

The frame reader, writer, graph selection, LZ4, numeric transforms and
record transposition live in `lib/`. [hashlib](https://pub.dev/packages/hashlib)
supplies XXH3 and [zstd_neo](https://pub.dev/packages/zstd_neo) supplies
the Dart Zstandard codec. The package uses their byte-list APIs.

## Develop

```sh
dart pub get
(cd test_integration && dart pub get && dart run main.dart)
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test -p vm
dart test -p node
dart test -P wasm
sh scripts/coverage.sh
dart run benchmark/openzl.dart --quick --verify
```

Use `scripts\coverage.bat` on Windows. The Wasm preset uses Chrome.
The microbench suite covers 32 B, 1 KiB and 1 MiB inputs for repeated text,
little-endian counters and pseudo-random bytes.

### Optional interoperability check

The unit tests use checked-in frames from
[Meta OpenZL at eff3d2c8](https://github.com/meta/openzl/tree/eff3d2c8db854108e8b5b6ce178a41640740f3c9).
The optional C program in `tool/` is only a test oracle. To regenerate the
fixtures in memory and verify 336 Dart frames against the C decoder, build
that revision with its pinned Zstandard and LZ4 dependencies. On Linux,
with `REF` pointing to the reference checkout, run the following.

```sh
git -C "$REF" submodule update --init deps/lz4 deps/zstd
make -C "$REF" libopenzl.a
mkdir -p build
cc -I"$REF/include" -I"$REF/src" tool/reference.c "$REF/libopenzl.a" \
  "$REF/deps/zstd/lib/libzstd.a" "$REF/deps/lz4/lib/liblz4.a" -lm -o build/reference
dart run tool/check_reference.dart build/reference
```

The three arguments to the C program select a graph, frame version and
checksum flags. It reads and writes hex. For example, `echo 616263 | build/reference 0 28 3`
writes the stored frame for `abc` with both checksums. A graph of `-1`
decodes a frame.
