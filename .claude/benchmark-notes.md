# Benchmark: notes for openzl

Read with the shared `benchmark` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/benchmark/SKILL.md>,
or `../agent-skills/plugins/dart/skills/benchmark/SKILL.md`). These notes win
where the two disagree.

- **Suite** — `benchmark/openzl.dart` measures the default graph at 32 B,
  1 KiB and 1 MiB and every explicit graph at 1 MiB. Build inputs and
  verify round trips outside the timed call. Use original bytes for both
  directions. Each decoder gets its own codec's frame.
- **Comparisons** — `benchmark/benchmark.dart` adds standalone Zstandard,
  gzip and zlib on identical text, counters and random bytes.
  `dart run benchmark/ratios.dart` prints just ratios and frame sizes.
- **Preview** — `dart run benchmark/benchmark.dart --quick --verify
  --out=build/preview.md`. Omit `--out` for console tables. Filters match
  paths such as `Encode / 1 MiB / OpenZL lz4`.
- **Refresh** — Run `sh scripts/benchmark.sh` or `scripts\benchmark.bat`
  on the reference machine. They test, compile the suite to native code,
  run `--full --verify`, save raw samples to `build/benchmark.jsonl` and
  update both BENCHMARK.md and the README. To re-embed the existing
  report, run `dart run tool/sync_benchmark_readme.dart`.
