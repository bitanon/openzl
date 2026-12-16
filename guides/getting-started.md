# Getting started

This guide takes you from an empty project to a compressed frame and back.
It needs no knowledge of compression.

## Install

```sh
dart pub add openzl
```

openzl needs Dart 3.0.0 or later and runs everywhere Dart runs: the VM,
Flutter on mobile and desktop, and the web. One import brings in the whole
API:

```dart
import 'package:openzl/openzl.dart';
```

## Compress and restore

`openzl` is a ready-made codec. `encode` turns bytes into one compressed
frame, and `decode` turns the frame back into the same bytes:

```dart
import 'dart:convert';

import 'package:openzl/openzl.dart';

void main() {
  final input = utf8.encode('hello, hello, hello, hello');
  final frame = openzl.encode(input);
  final restored = openzl.decode(frame);
  print(utf8.decode(restored)); // hello, hello, hello, hello
}
```

Both take a `List<int>` of bytes and return a `Uint8List`. A frame is
self-contained: it records how it was compressed, so `openzl.decode` reads
any frame this package supports, whatever options wrote it.

## Where openzl shines

openzl looks for structure in the bytes, such as a list of numbers that
change by the same step. Generic compressors such as Zstandard and gzip
look for repeated strings, and a list of distinct numbers has none. The
[Quickstart](../README.md#-quickstart) stores 1000 timestamps, one minute
apart, as 32-bit integers:

```text
4000 bytes => 46 bytes >>> 1.15%
[zstd] 4000 bytes => 2818 bytes
```

The frame holds the first timestamp and the step. Text has no such
structure: there the default graph falls back to LZ4 or Zstandard, and
frames come out about as small as Zstandard's own. See
[Choosing a graph](choosing-a-graph.md).

## Pick the options

`OpenZLCodec` takes the options. The defaults suit most data:

```dart
const codec = OpenZLCodec(
  graph: OpenZLGraph.auto, // how to compress each block
  level: 3, // Zstandard level, 1 to 22
  checksum: true, // write XXH3 checksums into the frame
  maxOutputSize: 256 << 20, // decode at most 256 MiB
);
```

A higher `level` makes Zstandard, where the graph uses it, search harder
for repeats: frames get smaller, encoding slower, and decoding stays as
fast. [Performance and platforms](performance-and-platforms.md#compression-level)
shows what each level costs.

Checksums cost one byte for the frame header and eight for each block of
up to 1 MiB: `abc` takes 23 bytes with them and 14 without. Keep them on unless every
byte counts and something else checks the data.

## When something is wrong

openzl throws two kinds of errors:

- **`ArgumentError`** for a mistake in your call: a value that is not a
  byte, an input the chosen graph cannot take, a level outside 1 to 22,
  or a negative limit.
- **`FormatException`** for a frame that is corrupt, truncated, too large
  for the limits, or written with OpenZL features this package does not
  read.

```dart
try {
  openzl.decode([1, 2, 3]);
} on FormatException catch (e) {
  print(e.message); // Truncated OpenZL frame
}
```

Catch `FormatException` around every `decode` of data that comes from a
file, a network or a user. [Decoding untrusted frames](untrusted-frames.md)
covers the limits to set as well.

## Next steps

- [How OpenZL works](how-openzl-works.md): frames, blocks, graphs and
  transforms, in plain words.
- [Choosing a graph](choosing-a-graph.md): which graph fits your data.
- The runnable [showcase](../example/showcase_example.dart) and
  [example](../example/openzl_example.dart).

[All guides](README.md) · Next: [How OpenZL works](how-openzl-works.md)
