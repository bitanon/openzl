# Benchmarking

This guide covers the benchmark suite: what it measures, how to preview it
while you work, how a speed change is proven, and how the published tables
are refreshed. The suite uses [microbench](https://pub.dev/packages/microbench).

## What is measured

Each run builds eight inputs of 1 MiB from seed 421, in this order:

- **Timestamps:** 64-bit microsecond times about a second apart.
- **Counters:** consecutive 32-bit integers.
- **Codes:** 300 distinct 32-bit codes in random order.
- **Readings:** a float32 sensor walk in steps of 0.01.
- **Records:** 16-byte rows of an ID, a time, a kind, flags and a float32
  value.
- **Weights:** normally distributed float32 weights.
- **Logs:** web server access log lines.
- **Random:** random bytes.

Numbers are little-endian. Each input also carries the record layout that
the `transpose` and `fields` graphs get: 8-byte values for Timestamps,
fields of 4, 4, 2, 2 and 4 bytes for Records, single bytes for Logs and
Random, and 4 bytes otherwise.

Every OpenZL graph and setting and every other codec runs on all eight at
1 MiB. OpenZL `auto` and Zstandard level 3, in pure Dart and in C, also run
on the first 32 bytes and 1 KiB of each input. Every frame is decoded and
compared with its input before timing starts, and each decoder is timed on
its own codec's frame. Throughput is in uncompressed MiB/s in both
directions.

The other codecs come from these packages:

| Rows                                      | Package          | Code          |
| ----------------------------------------- | ---------------- | ------------- |
| Zstandard 1, 3 and 19, zlib, bzip2 and xz | `archive`        | pure Dart     |
| Brotli 5                                  | `brotli_fast`    | pure Dart     |
| LZ4                                       | `dart_lz4`       | pure Dart     |
| Zstandard 3, Brotli 5 and LZ4, native     | `es_compression` | C through FFI |
| zlib, native                              | `dart:io`        | C in the VM   |

The native rows show what C reaches and are never marked fastest.
`es_compression` ships its libraries for Windows, Linux and macOS, and the
suite finds them through `.dart_tool/package_config.json`, so run it from
the repository root. A native row whose library does not load is left out,
with a message on standard error.

The report opens with a scorecard: for each input, the ratio of OpenZL
`auto` beside the best ratio of the other codecs, and its frame size,
encode speed and decode speed against pure-Dart Zstandard level 3. The
full ratio, encode and decode tables follow, then the small inputs.

| File                       | What it measures                                                    |
| -------------------------- | ------------------------------------------------------------------- |
| `benchmark/corpus.dart`    | the eight inputs and their record layouts                           |
| `benchmark/openzl.dart`    | every OpenZL graph and setting at 1 MiB, and `auto` on small inputs |
| `benchmark/codecs.dart`    | the other codecs, in pure Dart and in C                             |
| `benchmark/benchmark.dart` | all of the above, and the full report                               |
| `benchmark/ratios.dart`    | compression ratios of every codec, no timing                        |
| `benchmark/report.dart`    | the Markdown report that becomes BENCHMARK.md                       |

## A quick preview

```sh
dart run benchmark/openzl.dart --quick --verify       # openzl only
dart run benchmark/benchmark.dart --quick --verify    # with the other codecs
dart run benchmark/ratios.dart                        # compression ratios
```

Add `--out=build/preview.md` to write the Markdown tables to a file. A
filter limits the run to matching paths, such as
`Encode / 1 MiB / OpenZL lz4`.

`dart run` uses the JIT, and `--quick` takes few samples, so treat a
preview as a hint. The published numbers come from a native build.

## Proving a speed change

A change made for speed is kept only if it is faster and changes nothing
else:

1. **The same output.** Frames from every graph over a set of inputs, and
   the decoded bytes, must be identical before and after. Hash them on
   both sides and compare.
2. **Before and after on one machine.** Build the old code in a separate
   checkout or worktree and the new code in yours, compile both with
   `dart compile exe`, and run the affected rows on the same machine, one
   run at a time.
3. **The VM first.** The Dart VM, AOT, decides. The web must stay correct,
   but a VM gain is welcome even if dart2js gets slower.
4. **Rows you did not touch.** If they move as much as the ones you did,
   the difference is noise or code placement, not your change.

No measured gain means the change is reverted, however good it looks.

## Refreshing the published tables

The tables in [BENCHMARK.md](../BENCHMARK.md) and the README come from one
full run on a reference machine:

```sh
sh scripts/benchmark.sh       # scripts\benchmark.bat on Windows
```

The script runs the VM tests, compiles `benchmark/benchmark.dart` to a
native executable, runs it with `--full --verify`, and saves the report
to `build/benchmark.md` and the raw samples to `build/benchmark.jsonl`.
It measures about 480 cells and takes about an hour. Only after the run succeeds does it call `tool/sync_benchmark_readme.dart`,
which copies the report to BENCHMARK.md and into the README between
`<!-- file: BENCHMARK.md -->` and `<!-- end BENCHMARK.md -->`.
To re-embed the current BENCHMARK.md without a new run, call the sync tool
alone:

```sh
dart run tool/sync_benchmark_readme.dart
```

The report ends with a "Measured on" line that names the processor count,
operating system and Dart version. That line is the only place a machine
is described; the docs point to it instead of naming hardware.

`test/benchmark_test.dart` checks the corpus, the ratio table, the report
and the sync tool, so a change that breaks them fails the tests.

[All guides](README.md) · Next: [Vocabulary](vocabulary.md)
