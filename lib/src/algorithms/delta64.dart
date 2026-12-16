// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// 64-bit integers in one int each, on the VM and dart2wasm. dart2js, whose
// integers are doubles, takes the 32-bit halves of `delta64_web.dart`; the
// test that compares the two runs on the VM.

import 'dart:typed_data';

import 'delta64_web.dart' as web;

// True only on dart2js. Every compiler folds it, so each keeps one path.
const _web = identical(1, 1.0);

/// The bits that the span of the first [count] signed differences between
/// consecutive 64-bit integers in [input] needs, 0 to 64.
int deltaSpanBits64(Uint8List input, int count) =>
    _web ? web.deltaSpanBits64(input, count) : _deltaSpanBits64(input, count);

/// The differences between consecutive 64-bit integers in [input] minus
/// the smallest, the smallest as 8 little-endian bytes, and the bits the
/// largest result needs: zero when all differences are equal, which leaves
/// the values empty. Null when the differences span 2^32 or more. [input]
/// holds at least two integers.
({Uint32List values, Uint8List min, int bits})? offsetDeltas64(
  Uint8List input,
) =>
    _web ? web.offsetDeltas64(input) : _offsetDeltas64(input);

/// The ZigZag-encoded difference of each 64-bit integer in [input] from
/// the one before, as little-endian bytes.
Uint8List zigzagDeltas64(Uint8List input) =>
    _web ? web.zigzagDeltas64(input) : _zigzagDeltas64(input);

int _deltaSpanBits64(Uint8List input, int count) {
  final bytes = ByteData.sublistView(input);
  var prev = bytes.getInt64(0, Endian.little);
  var lo = 0, hi = 0;
  for (var i = 1; i <= count; i++) {
    final value = bytes.getInt64(8 * i, Endian.little);
    final d = value - prev;
    if (i == 1 || d < lo) {
      lo = d;
    }
    if (i == 1 || d > hi) {
      hi = d;
    }
    prev = value;
  }
  return _spanBits(hi - lo);
}

({Uint32List values, Uint8List min, int bits})? _offsetDeltas64(
  Uint8List input,
) {
  final words = _words(input);
  var prev = words[0];
  var lo = words[1] - prev, hi = lo;
  for (var i = 1; i < words.length; i++) {
    final value = words[i];
    final d = value - prev;
    if (d < lo) {
      lo = d;
    } else if (d > hi) {
      hi = d;
    }
    prev = value;
  }
  final bits = _spanBits(hi - lo);
  if (bits > 32) {
    return null;
  }
  final min = Uint8List(8);
  ByteData.sublistView(min).setInt64(0, lo, Endian.little);
  final values = Uint32List(bits == 0 ? 0 : words.length - 1);
  for (var i = 0; i < values.length; i++) {
    values[i] = words[i + 1] - words[i] - lo;
  }
  return (values: values, min: min, bits: bits);
}

Uint8List _zigzagDeltas64(Uint8List input) {
  final words = _words(input);
  final out = Int64List(words.length - 1);
  for (var i = 0; i < out.length; i++) {
    final d = words[i + 1] - words[i];
    out[i] = (d << 1) ^ (d >> 63);
  }
  return Uint8List.view(out.buffer);
}

// The bit length of a span, which wraps negative from 2^63.
int _spanBits(int span) => span < 0 ? 64 : span.bitLength;

// [bytes] as 64-bit integers: a view, or a view of a copy when [bytes]
// does not start at a multiple of 8.
Int64List _words(Uint8List bytes) {
  final b = bytes.offsetInBytes & 7 == 0 ? bytes : Uint8List.fromList(bytes);
  return Int64List.view(b.buffer, b.offsetInBytes, b.length >>> 3);
}
