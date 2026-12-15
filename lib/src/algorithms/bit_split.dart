// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// The width in bytes of the integers that hold a field of [bits] bits.
int bitFieldWidth(int bits) => bits <= 8
    ? 1
    : bits <= 16
        ? 2
        : bits <= 32
            ? 4
            : 8;

/// Joins [fields], each [count] little-endian integers of [widths] bytes,
/// into integers of [outWidth] bytes: field i holds the [bits] above
/// those of the fields before it.
///
/// Like the C decoder, it does not mask a value to its field: higher bits
/// overlap the fields above, and bits past the output are dropped.
Uint8List joinBits(
  List<Uint8List> fields,
  List<int> widths,
  List<int> bits,
  int count,
  int outWidth,
) {
  if (outWidth == 8) {
    return _join64(fields, widths, bits, count);
  }
  final out = Uint32List(count);
  var shift = 0;
  for (var f = 0; f < fields.length; f++) {
    final List<int> values = switch (widths[f]) {
      1 => fields[f],
      2 => words16(fields[f]),
      _ => words32(fields[f]),
    };
    for (var i = 0; i < count; i++) {
      out[i] |= values[i] << shift;
    }
    shift += bits[f];
  }
  return switch (outWidth) {
    4 => out.buffer.asUint8List(),
    2 => Uint16List.fromList(out).buffer.asUint8List(),
    _ => Uint8List.fromList(out),
  };
}

// Joins fields into 64-bit integers, as low and high 32-bit halves: a
// shift of 32 bits or more is not exact on the web.
Uint8List _join64(
  List<Uint8List> fields,
  List<int> widths,
  List<int> bits,
  int count,
) {
  final out = Uint32List(2 * count);
  var shift = 0;
  for (var f = 0; f < fields.length; f++) {
    if (widths[f] == 8) {
      // A field of over 32 bits starts below bit 32.
      final words = words32(fields[f]);
      if (shift == 0) {
        out.setRange(0, 2 * count, words);
      } else {
        final back = 32 - shift;
        for (var j = 0; j < 2 * count; j += 2) {
          final lo = words[j];
          out[j] |= lo << shift;
          out[j + 1] |= words[j + 1] << shift | lo >>> back;
        }
      }
    } else {
      final List<int> values = switch (widths[f]) {
        1 => fields[f],
        2 => words16(fields[f]),
        _ => words32(fields[f]),
      };
      if (shift == 0) {
        for (var i = 0; i < count; i++) {
          out[2 * i] = values[i];
        }
      } else if (shift < 32) {
        final back = 32 - shift;
        for (var i = 0, j = 0; i < count; i++, j += 2) {
          final v = values[i];
          out[j] |= v << shift;
          out[j + 1] |= v >>> back;
        }
      } else {
        final up = shift - 32;
        for (var i = 0; i < count; i++) {
          out[2 * i + 1] |= values[i] << up;
        }
      }
    }
    shift += bits[f];
  }
  return out.buffer.asUint8List();
}
