# Benchmarking

This guide covers the benchmark suite: what it measures, how to preview it
while you work, how a speed change is proven, and how the published tables
are refreshed. The suite uses [microbench](https://pub.dev/packages/microbench).

## What is measured

Each run builds the same inputs, in the same order:

- **Text:** a repeated sensor line,
  `sensor=12,ts=2026-12-14T15:27:30Z,value=123.45`.
- **Counters:** consecutive little-endian 32-bit integers.
- **Random:** pseudorandom bytes from seed 421.

Each comes in 32 B, 1 KiB and 1 MiB. Every frame is decoded and compared
with its input before timing starts, and each decoder is timed on its own
codec's frame. Throughput is in uncompressed MiB/s in both directions.

| File                       | What it measures                                                         |
| -------------------------- | ------------------------------------------------------------------------ |
| `benchmark/openzl.dart`    | the default graph at every size, and every explicit graph at 1 MiB       |
| `benchmark/benchmark.dart` | the above, plus standalone Zstandard, gzip and zlib, and the full report |
| `benchmark/ratios.dart`    | frame sizes and compression ratios only, no timing                       |
| `benchmark/report.dart`    | the Markdown report that becomes BENCHMARK.md                            |

## A quick preview

```sh
dart run benchmark/openzl.dart --quick --verify       # openzl only
dart run benchmark/benchmark.dart --quick --verify    # with the other codecs
dart run benchmark/ratios.dart                        # frame sizes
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
Only after the run succeeds does it call `tool/sync_benchmark_readme.dart`,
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
