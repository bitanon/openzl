// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

const _start = '<!-- file: BENCHMARK.md -->';
const _end = '<!-- end BENCHMARK.md -->';

/// Replace one marked region, keeping the rest of the README byte for byte.
String embedBenchmark(String readme, String report) {
  final start = readme.indexOf(_start);
  final end = readme.indexOf(_end);
  if (start < 0 ||
      end < start ||
      start != readme.lastIndexOf(_start) ||
      end != readme.lastIndexOf(_end)) {
    throw const FormatException(
      'Expected one ordered pair of benchmark markers',
    );
  }
  if (report.trim().isEmpty ||
      report.contains(_start) ||
      report.contains(_end)) {
    throw const FormatException('Empty or nested benchmark report');
  }
  final eol = readme.startsWith('\r\n', start + _start.length) ? '\r\n' : '\n';
  final body = report.trimRight().replaceAll(RegExp(r'\r?\n'), eol);
  return readme.replaceRange(start + _start.length, end, '$eol$body$eol$eol');
}

/// With no arguments, re-embed the existing report. The benchmark scripts
/// supply a fresh file from build/ only after the full suite succeeds.
void main(List<String> args) {
  final readme = File('README.md');
  final benchmark = File('BENCHMARK.md');
  final source = args.isEmpty ? benchmark : File(args.single);
  final report = source.readAsStringSync();
  final updated = embedBenchmark(readme.readAsStringSync(), report);
  if (args.isNotEmpty) {
    benchmark.writeAsStringSync(report);
  }
  readme.writeAsStringSync(updated);
  stdout.writeln('Updated the benchmark section of README.md');
}
