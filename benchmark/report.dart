// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';

import 'package:microbench/microbench.dart';

import 'openzl.dart';
import 'ratios.dart';

String _flag(Measurement m) => m.relativeDeviation > 0.1 ? '†' : '';

String _bar(double fraction) {
  const blocks = ' ▏▎▍▌▋▊▉';
  final units = max(1, (fraction * 64).round());
  final partial = units % 8 == 0 ? '' : blocks[units % 8];
  return ('█' * (units ~/ 8) + partial).padRight(8, '·');
}

String _speed(Measurement m, double best, {bool bars = false}) {
  final value = (m.speed / (1 << 20)).toStringAsFixed(1);
  final speed = m.speed == best ? '**$value**' : value;
  final bar = bars ? ' `${_bar(m.speed / best)}`' : '';
  return '$speed${_flag(m)}$bar';
}

String _time(Measurement m) =>
    formatDuration(m.runtimeMicros).replaceAll(' us', ' µs') + _flag(m);

/// Combine both directions from the same run, reusing the auto measurements
/// for the cross-codec comparison.
String report(
  Comparison encode,
  Comparison decode,
  Map<String, List<int>> lengths,
) {
  final out = StringBuffer()
    ..writeln(
      'Throughput uses **uncompressed MiB/s** in both directions. '
      'Each codec restores the original bytes before timing starts.',
    )
    ..writeln()
    ..writeln('#### 1 · OpenZL graph speed')
    ..writeln()
    ..writeln(
      'Each cell shows **encode / decode** for one 1 MiB block. '
      'Bold marks the highest throughput in each direction.',
    )
    ..writeln()
    ..writeln('| Graph | ${patterns.join(' | ')} |')
    ..writeln('| :--- | ---: | ---: | ---: |');

  final directions = [encode, decode];
  final rows = [
    for (final table in directions)
      {for (final row in table.groups.last.rows) row.name: row.cells},
  ];
  final peers = [
    graphs.keys.first,
    ...algorithms.keys.where((name) => !graphs.containsKey(name)),
  ];
  String speeds(String name, int i, {bool bars = false}) {
    final names = bars ? peers : graphs.keys;
    return [
      for (final direction in rows)
        _speed(
          direction[name]![i]!,
          names.map((n) => direction[n]![i]!.speed).reduce(max),
          bars: bars,
        ),
    ].join(bars ? ' | ' : ' / ');
  }

  for (final name in graphs.keys) {
    out.write('| `${name.split(' ').last}` |');
    for (var i = 0; i < patterns.length; i++) {
      out.write(' ${speeds(name, i)} |');
    }
    out.writeln();
  }

  out
    ..writeln()
    ..writeln('<details>')
    ..writeln(
      '<summary>Default graph · encode / decode time per call by size</summary>',
    )
    ..writeln()
    ..writeln('| Input | ${patterns.join(' | ')} |')
    ..writeln('| :--- | ---: | ---: | ---: |');
  for (var g = 0; g < encode.groups.length; g++) {
    out.write('| ${encode.groups[g].name} |');
    for (var i = 0; i < patterns.length; i++) {
      final times = [
        for (final table in directions)
          _time(table.groups[g].rows.first.cells[i]!),
      ];
      out.write(' ${times.join(' / ')} |');
    }
    out.writeln();
  }

  out
    ..writeln()
    ..writeln('</details>')
    ..writeln()
    ..writeln('#### 2 · Compression ratio')
    ..writeln()
    ..writeln(
      'Original size (1 MiB) divided by complete frame size. '
      '**Bold** marks the smallest frames. Values below 1× indicate expansion.',
    )
    ..writeln()
    ..writeln(ratioTable(lengths, sizes.values.last))
    ..writeln('#### 3 · Codec throughput')
    ..writeln()
    ..writeln(
      'Each codec receives the same 1 MiB input and decodes its own frame. '
      'Bars scale to the fastest codec for each input and direction.',
    )
    ..writeln()
    ..writeln('| Input | Codec | Encode (MiB/s) | Decode (MiB/s) |')
    ..writeln('| :--- | :--- | ---: | ---: |');
  for (var i = 0; i < patterns.length; i++) {
    for (final name in peers) {
      final label = name == peers.first ? '**${patterns[i]}**' : '';
      out.writeln('| $label | $name | ${speeds(name, i, bars: true)} |');
    }
  }
  out
    ..writeln()
    ..writeln(
      '**Inputs** · Repeated sensor text, consecutive little-endian '
      '32-bit integers and pseudorandom bytes (seed 421).',
    )
    ..writeln()
    ..writeln(
      '**Settings** · OpenZL uses checksums and 4-byte records. '
      'Standalone Zstandard uses `zstd_neo` level 3 without a checksum. '
      'gzip and zlib use the `dart:io` defaults.',
    )
    ..writeln();
  if (directions.any((t) => t.warnings.isNotEmpty)) {
    out.writeln(
      '† Batch variation exceeded 10%. Treat these timings as approximate.\n',
    );
  }
  return out.toString();
}
