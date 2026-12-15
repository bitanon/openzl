// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// Undoes range packing: widens [data], integers of [width] bytes, to
/// integers of [target] bytes, at least [width], and adds the minimum
/// given as its low and high 32 bits, modulo the size of the target.
Uint8List unpackRange(
  Uint8List data,
  int width,
  int target,
  int minLo,
  int minHi,
) {
  final count = data.length ~/ width;
  final out = Uint8List(count * target);
  if (target == 8) {
    final words = words32(out);
    switch (width) {
      case 1:
        _widen64(data, words, minLo, minHi);
      case 2:
        _widen64(words16(data), words, minLo, minHi);
      case 4:
        _widen64(words32(data), words, minLo, minHi);
      default:
        _add64(words32(data), words, minLo, minHi);
    }
    return out;
  }
  final mask = wordMask(target);
  final words = switch (target) {
    1 => out,
    2 => words16(out),
    _ => words32(out),
  };
  switch (width) {
    case 1:
      _widen(data, words, minLo, mask);
    case 2:
      _widen(words16(data), words, minLo, mask);
    default:
      _widen(words32(data), words, minLo, mask);
  }
  return out;
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _widen(List<int> data, List<int> out, int min, int mask) {
  for (var i = 0; i < data.length; i++) {
    out[i] = (data[i] + min) & mask;
  }
}

// Integers of at most 32 bits into pairs of 32-bit words, low first.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _widen64(List<int> data, Uint32List out, int minLo, int minHi) {
  for (var i = 0; i < data.length; i++) {
    final lo = data[i] + minLo;
    out[2 * i] = lo;
    out[2 * i + 1] = minHi + (lo > 0xffffffff ? 1 : 0);
  }
}

// Pairs of 32-bit words plus the minimum, with the carry of the low words.
void _add64(Uint32List data, Uint32List out, int minLo, int minHi) {
  for (var i = 0; i < data.length; i += 2) {
    final lo = data[i] + minLo;
    out[i] = lo;
    out[i + 1] = data[i + 1] + minHi + (lo > 0xffffffff ? 1 : 0);
  }
}
