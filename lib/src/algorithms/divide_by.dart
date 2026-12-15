// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'delta.dart';

/// Undoes division: multiplies [data], integers of [width] bytes, by the
/// divisor given as its low and high 32 bits. Throws [FormatException]
/// when the divisor is zero or a product does not fit the width.
Uint8List multiplyBack(Uint8List data, int width, int lo, int hi) {
  if (lo == 0 && hi == 0) {
    throw const FormatException('Invalid divisor');
  }
  final out = Uint8List(data.length);
  if (width == 8) {
    _multiply64(words32(data), words32(out), lo, hi);
    return out;
  }
  final mask = wordMask(width);
  if (hi != 0 || lo > mask) {
    throw const FormatException('Invalid divisor');
  }
  switch (width) {
    case 1:
      _multiply(data, out, lo, mask);
    case 2:
      _multiply(words16(data), words16(out), lo, mask);
    default:
      _multiply(words32(data), words32(out), lo, mask);
  }
  return out;
}

// Products of at most 32 bits stay exact on JS.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _multiply(List<int> data, List<int> out, int divisor, int mask) {
  var max = 0;
  for (var i = 0; i < data.length; i++) {
    final v = data[i];
    if (v > max) {
      max = v;
    }
  }
  if (max > mask ~/ divisor) {
    throw const FormatException('Invalid quotient');
  }
  for (var i = 0; i < data.length; i++) {
    out[i] = data[i] * divisor;
  }
}

// 64-bit integers as pairs of 32-bit words, low first, multiplied in
// 16-bit limbs: every column sum stays below 2^36, exact on JS.
void _multiply64(Uint32List data, Uint32List out, int lo, int hi) {
  final b0 = lo & 0xffff, b1 = lo >>> 16, b2 = hi & 0xffff, b3 = hi >>> 16;
  for (var i = 0; i < data.length; i += 2) {
    final x = data[i], y = data[i + 1];
    final a0 = x & 0xffff, a1 = x >>> 16, a2 = y & 0xffff, a3 = y >>> 16;
    var c = a0 * b0;
    final r0 = c & 0xffff;
    c = c ~/ 0x10000 + a0 * b1 + a1 * b0;
    final r1 = c & 0xffff;
    c = c ~/ 0x10000 + a0 * b2 + a1 * b1 + a2 * b0;
    final r2 = c & 0xffff;
    c = c ~/ 0x10000 + a0 * b3 + a1 * b2 + a2 * b1 + a3 * b0;
    final r3 = c & 0xffff;
    // Every higher column must be zero.
    if (c >= 0x10000 ||
        a1 * b3 + a2 * b2 + a3 * b1 + a2 * b3 + a3 * b2 + a3 * b3 != 0) {
      throw const FormatException('Invalid quotient');
    }
    out[i] = r0 | r1 * 0x10000;
    out[i + 1] = r2 | r3 * 0x10000;
  }
}
