// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// Widens [values], integers of [width] bytes, to [outWidth] bytes, and
/// replaces each that equals the sentinel, given as its low and high 32
/// bits [lo] and [hi], with the next of [exceptions], integers of
/// [outWidth] bytes. Every exception must be used. The sentinel fits in
/// [width] bytes.
Uint8List unsentinel(
  Uint8List values,
  int width,
  Uint8List exceptions,
  int outWidth,
  int lo,
  int hi,
) {
  final count = values.length ~/ width;
  final out = Uint8List(count * outWidth);
  final List<int> keys = switch (width) {
    1 => values,
    2 => words16(values),
    _ => words32(values),
  };
  if (width == outWidth) {
    out.setAll(0, values);
  } else {
    // A narrower integer is at most 32 bits, its high half zero.
    final List<int> wide = outWidth == 2
        ? Uint16List.view(out.buffer)
        : Uint32List.view(out.buffer);
    final step = outWidth == 8 ? 2 : 1;
    for (var i = 0; i < count; i++) {
      wide[i * step] = keys[i];
    }
  }
  final available = exceptions.length ~/ outWidth;
  var used = 0;
  for (var i = 0; i < count; i++) {
    final match =
        width == 8 ? keys[2 * i] == lo && keys[2 * i + 1] == hi : keys[i] == lo;
    if (match) {
      if (used == available) {
        throw const FormatException('Invalid sentinel exceptions');
      }
      out.setRange(
          i * outWidth, (i + 1) * outWidth, exceptions, used * outWidth);
      used++;
    }
  }
  if (used != available) {
    throw const FormatException('Invalid sentinel exceptions');
  }
  return out;
}
