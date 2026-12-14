// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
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
    out.setAll(0, value);
    repeatBytes(out, 0, width, out.length);
  }
  return out;
}

/// Repeats the bytes from [start] to [pos] until [end], doubling the
/// available prefix at each step. The last repetition may be partial.
void repeatBytes(Uint8List out, int start, int pos, int end) {
  while (pos < end) {
    final next = min(end, pos + (pos - start));
    out.setRange(pos, next, out, start);
    pos = next;
  }
}
