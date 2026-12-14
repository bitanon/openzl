@echo off
setlocal
call dart test -p vm || exit /b 1
if not exist build mkdir build
call dart compile exe benchmark/benchmark.dart -o build\openzl-suite.exe || exit /b 1
build\openzl-suite.exe --full --verify --out=build/benchmark.md --save=build/benchmark.jsonl || exit /b 1
call dart run tool/sync_benchmark_readme.dart build/benchmark.md || exit /b 1
