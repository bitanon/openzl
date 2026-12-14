# Benchmark: notes for openzl

Read with the shared `benchmark` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/benchmark/SKILL.md>,
or `../agent-skills/plugins/dart/skills/benchmark/SKILL.md`). These notes win
where the two disagree.

- **Suite:** `benchmark/openzl.dart`, which `benchmark/benchmark.dart`
  runs: encoding and decoding of repeated text, little-endian counters and
  random bytes at 32 B, 1 KiB and 1 MiB. Add cases there. Build inputs and
  check round trips outside the measured closure.
- **Run:** `dart run benchmark/openzl.dart --quick --verify` on the JIT. For
  AOT, `dart compile exe benchmark/openzl.dart -o build/bench` and run the
  binary (`build/bench.exe` on Windows) with the same options.
- **Peers:** none: there is no other Dart OpenZL package. A change to graph
  selection reports the encoded size beside the throughput.
- **No BENCHMARK.md yet.** The siblings' `scripts/benchmark.sh` and
  `tool/sync_benchmark_readme.dart` arrive with the first table, measured
  on a reference machine, and its markers in README.
- Keep raw results in `build/`.
