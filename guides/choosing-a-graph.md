# Choosing a graph

A graph is the recipe the encoder follows for each block. `OpenZLGraph`
names the seven this package writes, and `OpenZLCodec(graph: ...)` picks
one. The choice changes only the encoder: `openzl.decode` reads every
graph's frames.

## The short answer

| Your data                                                        | Graph                                     |
| ---------------------------------------------------------------- | ----------------------------------------- |
| Unknown, mixed, or numbers stored as binary integers             | `auto`, the default                       |
| Text, JSON, logs, or anything without fixed-width numbers        | `auto`, or `zstd` to skip the comparison  |
| Fixed-width records: pixels, structs, rows of numeric fields     | `transpose` with `recordWidth`            |
| Already compressed or encrypted bytes                            | `store`, or skip compression              |

`bitpack`, `delta32`, `lz4` and `zstd` are single steps that `auto`
already tries. Pick one of them only when you know it fits and want the
encoder to skip the comparison.

## Each graph

| Graph       | What the encoder does                                                                                                      |
| ----------- | -------------------------------------------------------------------------------------------------------------------------- |
| `auto`      | Tries stored, constant, bit-packed, numeric (8 to 64-bit), LZ4, Huffman, FSE, Zstandard, column and token candidates per block, keeps the smallest. |
| `store`     | Writes the bytes as they are.                                                                                              |
| `bitpack`   | Stores each byte in as many bits as the largest byte of the block needs.                                                   |
| `delta32`   | Reads 32-bit little-endian integers and bit packs the ZigZag-encoded differences. Takes a multiple of 4 bytes.            |
| `transpose` | Groups the first byte of every record, then the second, and so on, then runs `auto` on the result, or on each group in a stream of its own. |
| `lz4`       | Compresses each block with LZ4.                                                                                            |
| `zstd`      | Compresses each block with Zstandard at `level`, 3 by default.                                                             |

[How OpenZL works](how-openzl-works.md#what-the-default-graph-tries)
describes the steps of `auto` in more detail.

## Text: auto or zstd

On text, `auto` tries Zstandard when the cheaper candidates shrink a block
less than 16 times, and then usually writes what the `zstd` graph writes:
Zstandard's own output plus about 25 bytes of frame and checksums. Name
`zstd` to skip the comparison, or to compress text that LZ4 already
shrinks more than 16 times even further:

```dart
const text = OpenZLCodec(graph: OpenZLGraph.zstd);
final frame = text.encode(utf8.encode(log));
```

In the [benchmark](../BENCHMARK.md), 1 MiB of repeated sensor text takes
4,202 bytes with `auto`, which keeps LZ4, and 179 with `zstd`. On the
access log of the [showcase](../example/showcase_example.dart), `zstd`
writes 1,456 bytes where standalone Zstandard writes 1,433.

## Records: use transpose

Records of the same width, such as RGB pixels or structs of numeric fields,
put unrelated bytes side by side: red, green, blue, red, green, blue.
`transpose` groups them by position, so all the red bytes come first, then
all the green, then all the blue, and `auto` then finds the structure in
the groups together, or in each group on its own when that is smaller:

```dart
const rgb = OpenZLCodec(graph: OpenZLGraph.transpose, recordWidth: 3);
final frame = rgb.encode(pixels); // pixels.length is a multiple of 3
```

`recordWidth` is the size of one record in bytes, from 1 to 1,048,576, and
defaults to 4. The input must hold whole records, or `encode` throws
`ArgumentError`. In the showcase, a 128 by 128 RGB gradient of 49,152 bytes
becomes a 953-byte frame, and 5,000 sensor records of 8 bytes go from
40,000 bytes to 3,521. Standalone Zstandard writes 34,629 and 20,696 bytes
for the same inputs. `auto` also groups records of 2, 4 or 8 bytes when
their first 4 KiB suggest it; name `transpose` for other widths, such as
these 3-byte pixels, or when you know the width.

Even better than records are separate columns: see
[Shaping data for compression](shaping-data.md#columns-beat-records).

## Already compressed data: store

JPEG, PNG, ZIP and encrypted bytes look random. No graph shrinks them, and
`auto` falls back to stored blocks. Its frame is the input plus about 24
bytes, but it still spends time trying. `store` skips the trying.

## Measure on your own data

The best graph depends on your bytes. Try them all on a real sample:

```dart
for (final graph in OpenZLGraph.values) {
  final codec = OpenZLCodec(graph: graph, recordWidth: 8);
  try {
    print('${graph.name}: ${codec.encode(sample).length} bytes');
  } on ArgumentError catch (e) {
    print('${graph.name}: ${e.message}');
  }
}
```

`delta32` and `transpose` throw when the sample does not hold whole
integers or records. For speed as well as size, see
[Performance and platforms](performance-and-platforms.md).

[All guides](README.md) · Next: [Shaping data for compression](shaping-data.md)
