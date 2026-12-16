// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// 64-bit integers on dart2js, as pairs of 32-bit words, low first, so that
// no shift reaches 32 bits. `delta64.dart` does the same in one int each,
// and calls these on dart2js.

import 'dart:typed_data';

import 'delta.dart' show words32;

/// The bits that the span of the first [count] signed differences between
/// consecutive 64-bit integers in [input] needs, 0 to 64.
int deltaSpanBits64(Uint8List input, int count) {
  final words = words32(Uint8List.sublistView(input, 0, 8 * count + 8));
  return _span(words).bits;
}

/// The differences between consecutive 64-bit integers in [input] minus
/// the smallest, the smallest as 8 little-endian bytes, and the bits the
/// largest result needs: zero when all differences are equal, which leaves
/// the values empty. Null when the differences span 2^32 or more. [input]
/// holds at least two integers.
({Uint32List values, Uint8List min, int bits})? offsetDeltas64(
  Uint8List input,
) {
  final words = words32(input);
  final (:bits, :lo, :hi) = _span(words);
  if (bits > 32) {
    return null;
  }
  final min = Uint8List(8);
  ByteData.sublistView(min)
    ..setUint32(0, lo, Endian.little)
    ..setUint32(4, hi, Endian.little);
  final values = Uint32List(bits == 0 ? 0 : (words.length >>> 1) - 1);
  for (var i = 0; i < values.length; i++) {
    // The span fits in 32 bits, so only the low words matter.
    values[i] = (words[2 * i + 2] - words[2 * i] - lo) & 0xffffffff;
  }
  return (values: values, min: min, bits: bits);
}

/// The ZigZag-encoded difference of each 64-bit integer in [input] from
/// the one before, as little-endian bytes.
Uint8List zigzagDeltas64(Uint8List input) {
  final words = words32(input);
  final out = Uint32List(words.length - 2);
  for (var i = 0; i < out.length; i += 2) {
    final a = words[i + 2] - words[i];
    final lo = a & 0xffffffff;
    final hi = (words[i + 3] - words[i + 1] - (a < 0 ? 1 : 0)) & 0xffffffff;
    // All ones when the difference is negative.
    final sign = -(hi >>> 31) & 0xffffffff;
    out[i] = ((lo << 1) & 0xffffffff) ^ sign;
    out[i + 1] = (((hi << 1) | (lo >>> 31)) & 0xffffffff) ^ sign;
  }
  return Uint8List.view(out.buffer);
}

// The smallest and largest signed difference between consecutive 64-bit
// integers in [words], as the low and high words of the smallest, and the
// bit length of their span.
({int bits, int lo, int hi}) _span(Uint32List words) {
  var minLo = 0, minHi = 0, maxLo = 0, maxHi = 0;
  for (var i = 2; i < words.length; i += 2) {
    final a = words[i] - words[i - 2];
    final lo = a & 0xffffffff;
    final hi = (words[i + 1] - words[i - 1] - (a < 0 ? 1 : 0)) & 0xffffffff;
    // Signed order: the high words as signed, then the low words.
    final key = hi.toSigned(32);
    if (i == 2 || key < minHi.toSigned(32) || (hi == minHi && lo < minLo)) {
      minLo = lo;
      minHi = hi;
    }
    if (i == 2 || key > maxHi.toSigned(32) || (hi == maxHi && lo > maxLo)) {
      maxLo = lo;
      maxHi = hi;
    }
  }
  final a = maxLo - minLo;
  final spanHi = (maxHi - minHi - (a < 0 ? 1 : 0)) & 0xffffffff;
  final bits = spanHi != 0 ? 32 + spanHi.bitLength : (a & 0xffffffff).bitLength;
  return (bits: bits, lo: minLo, hi: minHi);
}
