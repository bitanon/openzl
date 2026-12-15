// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// Splits [merged], 32-bit values, into runs of [sizes] values: run b
/// takes, in order, each value whose bit b is set in [bitsets], integers
/// of [width] bytes, one per value, until it is full. [total] is the sum
/// of [sizes].
///
/// Bits past the last run are ignored, like those of a full run, as in
/// the C decoder. Throws [FormatException] if a run is left short.
Uint8List unmergeSorted(
  Uint8List bitsets,
  int width,
  Uint8List merged,
  List<int> sizes,
  int total,
) {
  final runs = sizes.length;
  final out = Uint32List(total);
  final pos = Int32List(runs), ends = Int32List(runs);
  var p = 0;
  for (var b = 0; b < runs; b++) {
    pos[b] = p;
    ends[b] = p += sizes[b];
  }
  final values = words32(merged);
  final lowMask = runs >= 32 ? 0xffffffff : (1 << runs) - 1;
  final highMask = runs <= 32
      ? 0
      : runs == 64
          ? 0xffffffff
          : (1 << (runs - 32)) - 1;
  final List<int> low = switch (width) {
    1 => bitsets,
    2 => words16(bitsets),
    _ => words32(bitsets),
  };
  final step = width == 8 ? 2 : 1;
  for (var i = 0, j = 0; i < values.length; i++, j += step) {
    final v = values[i];
    // Each set bit, lowest first.
    for (var m = low[j] & lowMask; m != 0;) {
      final bit = m & -m;
      final b = bit.bitLength - 1;
      m ^= bit;
      if (pos[b] != ends[b]) {
        out[pos[b]++] = v;
      }
    }
    if (highMask != 0) {
      for (var m = low[j + 1] & highMask; m != 0;) {
        final bit = m & -m;
        final b = bit.bitLength + 31;
        m ^= bit;
        if (pos[b] != ends[b]) {
          out[pos[b]++] = v;
        }
      }
    }
  }
  for (var b = 0; b < runs; b++) {
    if (pos[b] != ends[b]) {
      throw const FormatException('Invalid merged values');
    }
  }
  return out.buffer.asUint8List();
}
