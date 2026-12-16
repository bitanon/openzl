// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math';

import 'package:microbench/microbench.dart';

import 'corpus.dart';
import 'openzl.dart';

/// Keep enough precision to show even a small expansion on random bytes.
String ratio(int original, int encoded) {
  final value = original / encoded;
  final decimals = value >= 1
      ? 2
      : value >= 0.99
          ? 5
          : 3;
  return '${formatDecimal(value, decimals)}×';
}

/// One row per codec and a column per input: original size divided by
/// frame size, the smallest frames in bold.
String ratioTable(Map<String, List<int>> lengths, int original) {
  final out = StringBuffer()..write(_header('Codec'));
  final best = _best(lengths.values, smaller: true);
  for (final MapEntry(:key, value: row) in lengths.entries) {
    out.write('| $key |');
    for (var i = 0; i < row.length; i++) {
      out.write(' ${_mark(ratio(original, row[i]), row[i] == best[i])} |');
    }
    out.writeln();
  }
  return out.toString();
}

/// Combine both directions and the frame sizes of one run into the report.
/// [frames] holds each row's frame lengths for one block of each input, and
/// [smallFrames] those of the small rows by size.
String report(
  Comparison encode,
  Comparison decode,
  Map<String, List<int>> frames,
  Map<String, Map<String, List<int>>> smallFrames,
) {
  final speeds = [_cells(encode, block), _cells(decode, block)];
  final out = StringBuffer()
    ..writeln(
      'Each table measures ${inputs.length} inputs of 1 MiB, from timestamps '
      'to random bytes. Speeds are **uncompressed MiB/s** in both directions, '
      'and every codec restores the original bytes before timing starts. '
      'The native rows call C libraries through FFI, for reference.',
    )
    ..writeln()
    ..writeln('#### 1 · At a glance')
    ..writeln()
    ..writeln(
      'OpenZL `auto` on each input, against the best ratio of the codecs '
      'besides OpenZL and against $zstandard, the pure-Dart Zstandard that '
      'OpenZL runs on its streams. **Bold** marks a win for OpenZL.',
    )
    ..writeln()
    ..writeln(
      '| Input | OpenZL ratio | Best other ratio | Frame vs $zstandard '
      '| Encode vs $zstandard | Decode vs $zstandard |',
    )
    ..writeln('| :--- | ---: | ---: | :--- | :--- | :--- |');

  final others = {
    for (final MapEntry(:key, :value) in frames.entries)
      if (!key.startsWith('OpenZL')) key: value,
  };
  var smallest = 0;
  var smaller = 0;
  final faster = [0, 0];
  final slower = [0, 0];
  for (var i = 0; i < inputs.length; i++) {
    final own = frames[auto]![i];
    final other =
        others.entries.reduce((a, b) => b.value[i] < a.value[i] ? b : a);
    final size = frames[zstandard]![i] / own;
    if (own <= other.value[i]) {
      smallest++;
    }
    if (size >= 1.01) {
      smaller++;
    }
    out.write(
      '| ${inputs[i].name} '
      '| ${_mark(ratio(blockSize, own), own <= other.value[i])} '
      '| ${ratio(blockSize, other.value[i])} (${other.key}) '
      '| ${_versus(size, 1.01, 'smaller', 'larger', 'same size')} |',
    );
    for (var d = 0; d < 2; d++) {
      final speed = speeds[d][auto]![i]!.throughput /
          speeds[d][zstandard]![i]!.throughput;
      if (speed >= 1.05) {
        faster[d]++;
      } else if (speed <= 1 / 1.05) {
        slower[d]++;
      }
      out.write(
          ' ${_versus(speed, 1.05, 'faster', 'slower', 'about the same')} |');
    }
    out.writeln();
  }
  final n = inputs.length;
  out
    ..writeln()
    ..writeln(
      '- Smaller frames than any codec besides OpenZL on $smallest of $n '
      'inputs, and smaller than $zstandard on $smaller.',
    )
    ..writeln(
      '- Encodes faster than $zstandard on ${faster[0]} of $n inputs and '
      'slower on ${slower[0]}; decodes faster on ${faster[1]} and slower on '
      '${slower[1]}.',
    )
    ..writeln()
    ..writeln('#### 2 · Compression ratio')
    ..writeln()
    ..writeln(
      'Original size divided by complete frame size, headers and checksums '
      'included. **Bold** marks the smallest frame of each input. Values '
      'below 1× mean the frame is larger than the input.',
    )
    ..writeln()
    ..write(ratioTable(frames, blockSize))
    ..writeln()
    ..writeln('<details>')
    ..writeln('<summary>Frame sizes in bytes</summary>')
    ..writeln()
    ..write(_header('Codec'));
  for (final MapEntry(:key, :value) in frames.entries) {
    out.writeln('| $key | ${value.map(_bytes).join(' | ')} |');
  }
  out
    ..writeln()
    ..writeln('</details>')
    ..writeln();

  for (var d = 0; d < 2; d++) {
    out
      ..writeln('#### ${3 + d} · ${d == 0 ? 'Encode' : 'Decode'} speed (MiB/s)')
      ..writeln()
      ..writeln(
        'Uncompressed MiB/s on one 1 MiB block. **Bold** marks the fastest '
        'pure-Dart codec of each input.',
      )
      ..writeln()
      ..write(_header('Codec'));
    final best = _best(
      [
        for (final MapEntry(:key, :value) in speeds[d].entries)
          if (!key.endsWith(native)) [for (final m in value) _throughput(m)],
      ],
      smaller: false,
    );
    for (final MapEntry(:key, :value) in speeds[d].entries) {
      out.write('| $key |');
      for (var i = 0; i < value.length; i++) {
        final m = value[i];
        final text = m == null ? '-' : _mib(m.throughput) + _flag(m);
        final top =
            m != null && !key.endsWith(native) && m.throughput == best[i];
        out.write(' ${_mark(text, top)} |');
      }
      out.writeln();
    }
    out.writeln();
  }

  final sizes = smallSizes.keys.toList();
  out
    ..writeln('#### 5 · Small inputs: compression ratio')
    ..writeln()
    ..writeln(
      'The first ${sizes.join(' and ')} of each input. **Bold** marks the '
      'smallest frame.',
    )
    ..writeln()
    ..write(_header('Size', 'Codec'));
  for (final size in sizes) {
    final lengths = smallFrames[size]!;
    final best = _best(lengths.values, smaller: true);
    var first = true;
    for (final MapEntry(:key, :value) in lengths.entries) {
      out.write('| ${first ? size : ''} | $key |');
      first = false;
      for (var i = 0; i < value.length; i++) {
        final text = ratio(smallSizes[size]!, value[i]);
        out.write(' ${_mark(text, value[i] == best[i])} |');
      }
      out.writeln();
    }
  }
  out.writeln();

  for (var d = 0; d < 2; d++) {
    final table = d == 0 ? encode : decode;
    out
      ..writeln(
        '#### ${6 + d} · Small inputs: ${d == 0 ? 'encode' : 'decode'} time',
      )
      ..writeln()
      ..writeln(
        'Time per call. **Bold** marks the fastest pure-Dart codec.',
      )
      ..writeln()
      ..write(_header('Size', 'Codec'));
    for (final size in sizes) {
      final cells = _cells(table, size);
      final best = _best(
        [
          for (final MapEntry(:key, :value) in cells.entries)
            if (!key.endsWith(native)) [for (final m in value) _throughput(m)],
        ],
        smaller: false,
      );
      var first = true;
      for (final MapEntry(:key, :value) in cells.entries) {
        out.write('| ${first ? size : ''} | $key |');
        first = false;
        for (var i = 0; i < value.length; i++) {
          final m = value[i];
          final text =
              m == null ? '-' : formatDuration(m.runtimeMicros) + _flag(m);
          final top =
              m != null && !key.endsWith(native) && m.throughput == best[i];
          out.write(' ${_mark(text, top)} |');
        }
        out.writeln();
      }
    }
    out.writeln();
  }

  out
    ..writeln(
      '**Inputs** · Each input comes from seed 421. ${[
        for (final input in inputs) '${input.name}: ${input.about}',
      ].join('; ')}.',
    )
    ..writeln()
    ..writeln(
      '**Settings** · OpenZL writes checksums and compresses at level 3 '
      'unless a row says otherwise; `transpose` and `fields` get each '
      "input's record layout. Zstandard writes no checksum, and the other "
      'codecs use their defaults.',
    )
    ..writeln()
    ..writeln(
      '**Codecs** · Zstandard, zlib, bzip2 and xz come from `archive`, '
      'Brotli from `brotli_fast` and LZ4 from `dart_lz4`, all in pure Dart. '
      'The native rows call C through `es_compression`, and zlib through '
      '`dart:io`.',
    )
    ..writeln()
    ..writeln('- **archive** : https://pub.dev/packages/archive')
    ..writeln('- **brotli_fast** : https://pub.dev/packages/brotli_fast')
    ..writeln('- **dart_lz4** : https://pub.dev/packages/dart_lz4')
    ..writeln('- **es_compression** : https://pub.dev/packages/es_compression')
    ..writeln();
  if (encode.warnings.isNotEmpty || decode.warnings.isNotEmpty) {
    out.writeln(
      '† Batch variation exceeded 10%. Treat these timings as approximate.\n',
    );
  }
  return out.toString();
}

/// A table header: [first] (and [second]) then a column per input.
String _header(String first, [String? second]) {
  final lead = [first, if (second != null) second];
  final columns = [...lead, for (final input in inputs) input.name];
  final align = [
    for (final _ in lead) ':---',
    for (final _ in inputs) '---:',
  ];
  return '| ${columns.join(' | ')} |\n| ${align.join(' | ')} |\n';
}

/// The best value of each column, the lowest when [smaller].
List<num> _best(Iterable<List<num>> rows, {required bool smaller}) => [
      for (var i = 0; i < rows.first.length; i++)
        rows.map((row) => row[i]).reduce(smaller ? min : max),
    ];

String _mark(String text, bool bold) => bold ? '**$text**' : text;

/// How many times [value] is past one, in words: "2.4× faster".
String _versus(
  double value,
  double tolerance,
  String more,
  String less,
  String same,
) {
  if (value < tolerance && value > 1 / tolerance) {
    return same;
  }
  final factor = value >= 1 ? value : 1 / value;
  final decimals = factor < 2
      ? 2
      : factor < 10
          ? 1
          : 0;
  final text =
      '${formatDecimal(factor, decimals)}× ${value >= 1 ? more : less}';
  return _mark(text, value >= 1);
}

Map<String, List<Measurement?>> _cells(Comparison table, String suite) => {
      for (final s in table.suites)
        if (s.name == suite)
          for (final row in s.rows) row.name: row.cells,
    };

double _throughput(Measurement? m) => m == null ? 0 : m.throughput;

String _mib(double throughput) {
  final value = throughput / (1 << 20);
  return value.toStringAsFixed(value < 10 ? 2 : 1);
}

String _flag(Measurement m) => m.relativeDeviation > 0.1 ? '†' : '';

String _bytes(int value) => value
    .toString()
    .replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => '${m[0]},');
