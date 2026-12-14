# Benchmarking openzl

Run `dart run benchmark/openzl.dart --quick --verify` for the JIT.
`benchmark/benchmark.dart` delegates to the same suite. For AOT compile
with `dart compile exe benchmark/openzl.dart -o build/bench` and run the
binary with the same options. Use `build/bench.exe` on Windows.

The harness uses microbench's `runMain` and `compare` with groups for
encoding and decoding repeated text, counters and random bytes. Add cases
in `benchmark/openzl.dart`. Generate inputs and verify round trips outside
the measured closure. Compare encoded size alongside throughput for graph
selection changes. Keep raw results in `build/`. There is no generated
benchmark document in this repository.
