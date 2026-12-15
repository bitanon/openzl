// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZstdCodec;
import 'package:microbench/microbench.dart';

import 'openzl.dart';

/// Standalone codecs use the same public one-shot API as the OpenZL graphs.
final Codecs algorithms = {
  ...graphs,
  'Zstandard': const ZstdCodec(frameChecksum: false),
  'gzip': gzip,
  'zlib': zlib,
};

/// Complete frame lengths, including headers and any checksums.
Map<String, List<int>> frameSizes(List<Uint8List> inputs) => {
      for (final MapEntry(:key, :value) in algorithms.entries)
        key: [for (final data in inputs) checkedFrame(key, value, data).length],
    };

/// Keep enough precision to show even a small expansion on random bytes.
String ratio(int original, int encoded) {
  final value = original / encoded;
  return '${formatDecimal(value, value < 1 ? 5 : 2)}×';
}

/// Show the exact number of bytes alongside the compression factor.
String ratioTable(Map<String, List<int>> lengths, int original) {
  final best = [
    for (var i = 0; i < patterns.length; i++)
      lengths.values.map((row) => row[i]).reduce((a, b) => a < b ? a : b),
  ];
  final out = StringBuffer()
    ..writeln('| Codec | ${patterns.join(' | ')} |')
    ..writeln('| :--- | ---: | ---: | ---: |');
  for (final MapEntry(:key, value: row) in lengths.entries) {
    out.write('| $key |');
    for (var i = 0; i < row.length; i++) {
      final factor = ratio(original, row[i]);
      final bytes = row[i].toString().replaceAllMapped(
            RegExp(r'\d(?=(\d{3})+$)'),
            (m) => '${m[0]},',
          );
      final label = row[i] == best[i] ? '**$factor**' : factor;
      out.write(' $label · $bytes B |');
    }
    out.writeln();
  }
  return out.toString();
}

void main() {
  final data = corpus().values.last;
  print(ratioTable(frameSizes(data), data.first.length));
}
