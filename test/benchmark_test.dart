// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/microbench.dart'
    show Comparison, ComparisonGroup, ComparisonRow, Measurement;
import 'package:test/test.dart';

import '../benchmark/openzl.dart';
import '../benchmark/ratios.dart';
import '../benchmark/report.dart';
import '../tool/sync_benchmark_readme.dart';
import 'utils.dart';

void main() {
  group('Benchmark report', () {
    test('compares complete frames on the same input', () {
      final data = corpus()['32 B']!;
      expect(data[1].take(12), [0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0]);
      final lengths = frameSizes(data);
      expect(lengths['gzip'], [
        for (final bytes in data) gzip.encode(bytes).length,
      ]);
      expect(lengths['zlib'], [
        for (final bytes in data) zlib.encode(bytes).length,
      ]);
    });

    test('ratios include expansion and mark every tie by exact size', () {
      final table = ratioTable({
        'A': [500, 1000, 1001],
        'B': [250, 1000, 1002],
      }, 1000);
      expect(
        table,
        contains(
          '| A | 2× · 500 B | **1×** · 1,000 B | **0.999×** · 1,001 B |',
        ),
      );
      expect(
        table,
        contains(
          '| B | **4×** · 250 B | **1×** · 1,000 B | 0.998× · 1,002 B |',
        ),
      );
    });

    test('ranks encode and decode separately within each comparison', () {
      // For a 1 MiB input, 0.25 s gives 4 MiB/s and 0.5 s gives 2 MiB/s.
      Comparison times(String fastest) {
        return Comparison(
          columns: patterns,
          groups: [
            ComparisonGroup('1 MiB', [
              for (final name in algorithms.keys)
                ComparisonRow(
                  name,
                  List.filled(
                    patterns.length,
                    Measurement.fromSamples([
                      name == fastest ? 250000 : 500000,
                    ], size: 1 << 20),
                  ),
                ),
            ]),
          ],
        );
      }

      final result = report(times('OpenZL lz4'), times('gzip'), {
        for (final name in algorithms.keys) name: [1024, 1024, 1024],
      });
      expect(result, contains('| `lz4` | **4.0** / **2.0** |'));
      expect(
        result,
        contains('|  | gzip | **2.0** `████████` | **4.0** `████████` |'),
      );
      expect(
        result,
        contains(
          '| **Text** | OpenZL auto | **2.0** `████████` | 2.0 `████····` |',
        ),
      );
      expect(result, isNot(contains('†')));
    });
  });

  group('Benchmark README sync', () {
    const start = '<!-- file: BENCHMARK.md -->';
    const end = '<!-- end BENCHMARK.md -->';
    for (final eol in ['\n', '\r\n']) {
      test(
        'preserves surrounding content and ${eol.length == 1 ? 'LF' : 'CRLF'}',
        () {
          final original = ['Before', start, 'old', end, 'After'].join(eol);
          final updated = embedBenchmark(original, 'first\nsecond\n');
          expect(
            updated,
            ['Before', start, 'first', 'second', '', end, 'After'].join(eol),
          );
          expect(embedBenchmark(updated, 'first\r\nsecond\r\n'), updated);
        },
      );
    }
    test('rejects absent, reversed or repeated markers', () {
      for (final malformed in [
        '',
        start,
        end,
        '$end$start',
        '$start$start$end',
        '$start$end$end',
      ]) {
        expect(
          () => embedBenchmark(malformed, 'new'),
          throwsWith<FormatException>(
            'FormatException: Expected one ordered pair of benchmark markers',
          ),
        );
      }
    });
    test('rejects blank reports and marker injection', () {
      for (final report in ['  ', start, end]) {
        expect(
          () => embedBenchmark('$start\n$end', report),
          throwsWith<FormatException>(
            'FormatException: Empty or nested benchmark report',
          ),
        );
      }
    });
  });
}
