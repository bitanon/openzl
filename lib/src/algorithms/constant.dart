// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/limits.dart';

/// Repeats [value], one element of [width] bytes, [count] times, writing at
/// most [limit] bytes.
Uint8List expandConstant(Uint8List value, int count, int width, int limit) {
  if (value.length != width) {
    throw const FormatException('Invalid constant');
  }
  checkOutputSize(count * width, limit);
  final out = Uint8List(count * width);
  if (width == 1) {
    out.fillRange(0, count, value[0]);
  } else {
    // Double the copied prefix each time.
    out.setAll(0, value);
    for (var p = width; p < out.length; p *= 2) {
      out.setRange(p, p * 2 < out.length ? p * 2 : out.length, out);
    }
  }
  return out;
}
