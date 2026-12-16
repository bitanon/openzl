// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/microbench.dart'
    show
        Comparison,
        ComparisonRow,
        ComparisonSuite,
        Measurement,
        formatDuration;
import 'package:test/test.dart';

import '../benchmark/corpus.dart';
import '../benchmark/openzl.dart';
import '../benchmark/report.dart';
import '../tool/sync_benchmark_readme.dart';
import 'utils.dart';

void main() {
  group('Benchmark report', () {
    final data = corpus();

    test('builds every input the same way and in whole records', () {
      expect(data, hasLength(inputs.length));
      expect({for (final input in inputs) input.name}, hasLength(8));
      expect(data[1].take(12), [0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0]);
      for (var i = 0; i < inputs.length; i++) {
        final input = inputs[i];
        expect(data[i], hasLength(blockSize));
        expect(input.fields.reduce((a, b) => a + b), input.width);
        expect(input.build(1024), data[i].sublist(0, 1024));
        for (final size in [blockSize, ...smallSizes.values]) {
          expect(size % input.width, 0, reason: input.name);
        }
      }
    });

    test('compares complete frames on the same input', () {
      final small = [for (final bytes in data) bytes.sublist(0, 1024)];
      final lengths = frameSizes({
        'gzip': (_) => gzip,
        'zlib': (_) => zlib,
      }, small);
      expect(lengths['gzip'], [
        for (final bytes in small) gzip.encode(bytes).length,
      ]);
      expect(lengths['zlib'], [
        for (final bytes in small) zlib.encode(bytes).length,
      ]);
    });

    test('ratios include expansion and mark every tie by exact size', () {
      final table = ratioTable({
        'A': [500, 1000, 1001, 4, 4, 4, 4, 4],
        'B': [250, 1000, 1002, 2, 2, 2, 2, 1400],
      }, 1000);
      expect(table, contains('| A | 2× | **1×** | **0.999×** | 250× |'));
      expect(table, contains('| B | **4×** | **1×** | 0.998× | **500×** |'));
      expect(table, contains(' | 0.714× |\n'));
    });

    test('scores OpenZL and ranks each direction without native rows', () {
      const native3 = '$zstandard$native';
      final rows = [auto, 'OpenZL store', zstandard, 'bzip2', native3];
      final small = [auto, zstandard, native3];
      // For a 1 MiB input, 0.25 s gives 4 MiB/s and 0.5 s gives 2 MiB/s.
      ComparisonSuite suite(
          String name, int size, List<String> rows, String fastest) {
        return ComparisonSuite(name, [
          for (final row in rows)
            ComparisonRow(
              row,
              List.filled(
                inputs.length,
                Measurement.fromSamples([
                  row == fastest ? 250000 : 500000,
                ], size: size),
              ),
            ),
        ]);
      }

      Comparison times(String fastest) {
        return Comparison(
          columns: [for (final input in inputs) input.name],
          suites: [
            suite(block, blockSize, rows, fastest),
            for (final MapEntry(:key, :value) in smallSizes.entries)
              suite(key, value, small, fastest),
          ],
        );
      }

      List<int> each(int value) => List.filled(inputs.length, value);
      final result = report(
        times(auto),
        times(native3),
        {
          auto: each(100),
          'OpenZL store': each(blockSize + 50),
          zstandard: each(250),
          'bzip2': [80, ...each(200).skip(1)],
          native3: each(240),
        },
        {
          for (final size in smallSizes.keys)
            size: {auto: each(45), zstandard: each(40), native3: each(40)},
        },
      );
      expect(
        result,
        contains(
          '| Timestamps | 10485.76× | 13107.2× (bzip2) | **2.5× smaller** '
          '| **2× faster** | about the same |',
        ),
      );
      expect(
        result,
        contains(
          '| Counters | **10485.76×** | 5242.88× (bzip2) | **2.5× smaller** '
          '| **2× faster** | about the same |',
        ),
      );
      expect(
        result,
        contains(
          '- Smaller frames than any codec besides OpenZL on 7 of 8 inputs, '
          'and smaller than Zstandard 3 on 8.\n'
          '- Encodes faster than Zstandard 3 on 8 of 8 inputs and slower on '
          '0; decodes faster on 0 and slower on 0.\n',
        ),
      );
      // Ratios: the smallest frame of each input, native rows included.
      expect(result, contains('| bzip2 | **13107.2×** | 5242.88× |'));
      expect(result, contains('| OpenZL store | 0.99995× | 0.99995× |'));
      // Frame sizes in bytes.
      expect(result, contains('| OpenZL store | 1,048,626 | 1,048,626 |'));
      // Speeds: a native row is never marked fastest, so ties among the
      // pure-Dart rows are.
      expect(result, contains('| $auto | **4.00** | **4.00** |'));
      expect(result, contains('| $native3 | 4.00 | 4.00 |'));
      expect(result, contains('| bzip2 | **2.00** | **2.00** |'));
      // Small inputs.
      expect(result, contains('| 1 KiB | $auto | 22.76× | 22.76× |'));
      expect(result, contains('| 32 B | $auto | 0.711× | 0.711× |'));
      expect(result, contains('|  | $zstandard | **0.8×** | **0.8×** |'));
      final fast = formatDuration(250000);
      final slow = formatDuration(500000);
      expect(result, contains('| 32 B | $auto | **$fast** | **$fast** |'));
      expect(result, contains('|  | $native3 | $fast | $fast |'));
      expect(result, contains('|  | $zstandard | **$slow** | **$slow** |'));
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
