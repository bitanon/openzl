#!/usr/bin/env sh
set -eu
dart test -p vm --coverage=coverage/data
dart run coverage:format_coverage --lcov --in=coverage/data --out=coverage/lcov.info --report-on=lib --packages=.dart_tool/package_config.json
dart run tool/check_coverage.dart
