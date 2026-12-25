# Performance and platforms

This guide covers what openzl costs in time and memory, how to choose a
graph for speed, and how it behaves on each platform. The numbers come from
[BENCHMARK.md](../BENCHMARK.md), where the "Measured on" line names the
machine. Measure your own data before you decide.

## What automatic selection costs

`auto` builds several candidates for each block and keeps the smallest, so
it encodes more slowly than any single graph it tries. Decoding runs only
the chosen transforms, so it is as fast as that graph alone.

| 1 MiB of        | `auto` encode / decode | Fastest explicit graph            |
| --------------- | ---------------------: | --------------------------------- |
| Text            |    694 / 3,148 MiB/s   | `lz4`: 1,101 / 3,228 MiB/s        |
| Counters        |  1,212 / 1,398 MiB/s   | `store`: 1,582 / 2,184 MiB/s      |
| Random bytes    |    685 / 2,152 MiB/s   | `store`: 1,450 / 2,156 MiB/s      |

On text, `auto` picks LZ4 after it has tried the other candidates, so
asking for `lz4` gives the same frame in less time. On counters, `auto`
finds the stride and writes 48 bytes; no explicit graph comes close. On
random bytes, it falls back to stored bytes.

`auto` tries Zstandard last, only on blocks of 256 bytes or more that the
cheaper candidates shrink less than 16 times, and keeps it only when it is
a sixteenth smaller. The sensor text above shrinks enough with LZ4 to skip
that step. Less repetitive text does not, and there `auto` spends about
the time of a `zstd` encode on top of the other candidates: on a 1 KiB
log, five to ten times longer than LZ4, for a frame 12 to 35% smaller.
Integers that repeat few values also get tokenized, which plans their
values and their indices as two more blocks: 1 MiB of float32 readings in
steps of 0.01 takes twice as long to encode, for a frame 47% smaller.
Values that differ widely, such as most floats, get a stream per byte
position: 1 MiB of float32 weights takes 2.2 times as long to encode, for
a frame 10% smaller.

So:

- Keep `auto` when the data varies or you are not sure of its shape.
- Name the graph when you know which one wins: `lz4` for text that must
  encode fast, `zstd` with a higher `level` for text that must be small,
  `transpose` for records, `fields` for records whose fields you know.
  [Choosing a graph](choosing-a-graph.md) shows how to measure each.
- `zstd` is slow on data that is not text: 259 MiB/s encoding counters,
  against 1,212 for `auto`.

## Compression level

`level` sets how hard Zstandard searches for repeats, from 1 to 22, and
defaults to 3. It changes only the blocks where Zstandard runs: every
block of `zstd`, and the blocks of `auto` and `transpose` where Zstandard
wins. Decoding is as fast at every level. With `auto`, in KiB per 1 MiB:

| 1 MiB of                          | Level 3 |     Level 6 |     Level 9 |  Level 19 |
| --------------------------------- | ------: | ----------: | ----------: | --------: |
| Logs                              |     197 |         170 |         156 |       140 |
| JSON                              |     158 |         133 |         122 |       107 |
| Source code                       |     208 |         182 |         177 |       157 |
| Text encode time, against level 3 |      1× | 2.5 to 3.5× | 3.5 to 4.5× | 35 to 70× |

Tokenized integers, such as float32 readings in steps of 0.01, take 112
to 113 KiB at every level, and 1.3, 1.6 and 5.4 times as long to encode
at levels 6, 9 and 19. Integers that `auto` stores as bit-packed
differences, such as counters, come out the same at every level, but
still take up to three times longer to encode at level 19, since `auto`
tries Zstandard on a sample first. Up to level 3, `auto` weighs speed
against size when two candidates come close; above it, the smaller one
wins. Raise the level for data you write once and read often; keep the
default when encoding speed matters.

## Small inputs

Every frame carries a header, the transform table of each block and,
by default, checksums. An empty frame is 20 bytes, 11 without checksums.
Each call also has a fixed time cost: about 1 to 4 µs to encode 32 bytes
and 250 to 450 ns to decode them.

When you compress many small messages, such as single records, put a batch
of them in one frame. The frame overhead is paid once and the transforms
see enough data to find structure. `auto` stores any block of 8 bytes or
fewer as is, tries the numeric pipelines only from 32 bytes and Zstandard
only from 256.

## Large inputs and memory

The encoder splits its input into blocks of 1 MiB and chooses a graph for
each one, so a large input costs about the same per byte as a 1 MiB one.
Memory is another matter: `encode` and `decode` hold the whole input and
the whole output, and the stream adapters collect the whole input before
they start. Plan for about twice the data size in memory, plus the
intermediate streams of one block.

`encodeParallel` spreads the blocks over isolates, for inputs of several
MiB: see [Encode in the background](streams-and-files.md#encode-in-the-background).
It copies the input once more, and each isolate has streams of its own.
To keep memory flat, split large data into separate frames of a size you
choose, as [Streams and files](streams-and-files.md#several-frames-in-one-file)
shows.

## Checksums

Checksums cost 1 byte in the header and 8 per block. They are XXH3, from
[hashlib](https://pub.dev/packages/hashlib), and the decoder verifies them
whenever a frame has them. Leave them on unless the frames already travel inside something
that checks integrity, and the bytes matter.

## Platforms

openzl is pure Dart, so the same code runs on the Dart VM, Flutter on every
platform, and the web through dart2js and dart2wasm. Each platform writes
the same frames, byte for byte, and the test suite runs on all of them.

Speed is a different matter:

- **The VM comes first.** The code is tuned for the Dart VM, AOT and JIT,
  which is where Flutter apps and servers run. The benchmark tables are
  VM numbers.
- **dart2js** represents integers as 64-bit floating-point numbers, exact
  only to 53 bits, with 32-bit bitwise operations. The code keeps every
  product below 2^53 and every shifted value within 32 bits, so the output
  is the same, but some steps take a slower path. Checksums, for example,
  read the low 32 bits of XXH3 from the digest bytes instead of from a
  64-bit integer.
- **dart2wasm** has real 64-bit integers and runs the VM's code paths.

If the web matters to you, measure there: the benchmark suite runs under
`dart run` only, but you can time `openzl.encode` in your own app.

## Measuring your data

The benchmark suite uses [microbench](https://pub.dev/packages/microbench):

```sh
dart run benchmark/benchmark.dart --quick --verify   # every table, quickly
dart run benchmark/ratios.dart                       # frame sizes only
```

For your own data, time a loop around `encode` and `decode` after a few
warm-up calls, and compare frame sizes with the loop in
[Choosing a graph](choosing-a-graph.md#measure-on-your-own-data). Run
it compiled with `dart compile exe` to see the speed a Flutter app or a
server gets.

[All guides](README.md) · Next: [Architecture](architecture.md)
