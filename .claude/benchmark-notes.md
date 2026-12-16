# Benchmark: notes for openzl

Read with the shared `benchmark` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/benchmark/SKILL.md>,
or `../agent-skills/plugins/dart/skills/benchmark/SKILL.md`). These notes win
where the two disagree.

- **Inputs** — `benchmark/corpus.dart` builds eight 1 MiB inputs from seed
  421 (Timestamps, Counters, Codes, Readings, Records, Weights, Logs,
  Random), each with the record layout `transpose` and `fields` get. The
  small sizes are the first 32 B and 1 KiB of each. A new input goes in
  `inputs` and needs a whole number of records at every size.
- **Suite** — `benchmark/openzl.dart` measures every OpenZL graph and
  setting at 1 MiB, `OpenZL auto` first. Build inputs and verify round
  trips outside the timed call. Use original bytes for both directions.
  Each decoder gets its own codec's frame.
- **Comparisons** — `benchmark/codecs.dart` holds the other codecs, and it
  is the only file that may import `es_compression`, `dart_lz4` or
  `brotli_fast`: CI removes them on Dart 3.0, where
  `test/benchmark_test.dart` still compiles `corpus.dart`, `openzl.dart`
  and `report.dart`. A row whose name ends in ` · native` runs C and is
  never marked fastest. The scorecard compares `OpenZL auto` with
  `Zstandard 3` by name. `dart run benchmark/ratios.dart` prints just the
  ratios.
- **Cost** — a `--full` run measures about 460 cells, about an hour. Each
  row added to `openzl` or `pure` adds 16 cells.
- **Left out** — `archive`'s xz encoder only stores (4.7.1), so xz has no
  row; check `ratios.dart` before adding a codec.
- **Preview** — `dart run benchmark/benchmark.dart --quick --verify
  --out=build/preview.md`. Omit `--out` for console tables. Filters match
  paths such as `Encode / 1 MiB / OpenZL lz4`.
- **Refresh** — Run `sh scripts/benchmark.sh` or `scripts\benchmark.bat`
  on the reference machine. They test, compile the suite to native code,
  run `--full --verify`, save raw samples to `build/benchmark.jsonl` and
  update both BENCHMARK.md and the README. To re-embed the existing
  report, run `dart run tool/sync_benchmark_readme.dart`.
