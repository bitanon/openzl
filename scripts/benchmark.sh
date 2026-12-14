#!/bin/sh
set -eu

dart test -p vm
mkdir -p build
dart compile exe benchmark/benchmark.dart -o build/openzl-suite
./build/openzl-suite --full --verify --out=build/benchmark.md --save=build/benchmark.jsonl
dart run tool/sync_benchmark_readme.dart build/benchmark.md
