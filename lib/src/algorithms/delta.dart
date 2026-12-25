// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Mask for arithmetic modulo the size of a 1-, 2- or 4-byte integer.
int wordMask(int width) => 0xffffffff >>> (32 - width * 8);

/// ZigZag encoding of a difference already reduced to [mask].
int zigzag(int difference, int mask) =>
    difference <= (mask >>> 1) ? difference * 2 : (mask - difference) * 2 + 1;

/// Reads the little-endian integer of [width] bytes, 1, 2 or 4, at [pos].
int readWord(ByteData bytes, int pos, int width) => switch (width) {
      1 => bytes.getUint8(pos),
      2 => bytes.getUint16(pos, Endian.little),
      _ => bytes.getUint32(pos, Endian.little),
    };

/// Writes the low [width] bytes of [x] at [pos], little-endian.
void writeWord(ByteData bytes, int pos, int width, int x) {
  switch (width) {
    case 1:
      bytes.setUint8(pos, x & 255);
    case 2:
      bytes.setUint16(pos, x & 65535, Endian.little);
    default:
      bytes.setUint32(pos, x & 0xffffffff, Endian.little);
  }
}

/// [bytes] as 16-bit integers: a view, or a view of a copy when [bytes]
/// does not start at an even offset. Every Dart platform is little-endian.
Uint16List words16(Uint8List bytes) {
  final b = bytes.offsetInBytes & 1 == 0 ? bytes : Uint8List.fromList(bytes);
  return Uint16List.view(b.buffer, b.offsetInBytes, b.length >>> 1);
}

/// [bytes] as 32-bit integers, as [words16] does.
Uint32List words32(Uint8List bytes) {
  final b = bytes.offsetInBytes & 3 == 0 ? bytes : Uint8List.fromList(bytes);
  return Uint32List.view(b.buffer, b.offsetInBytes, b.length >>> 2);
}

/// The ZigZag-encoded difference of each integer of [width] bytes in
/// [input] from the one before, and the bitwise OR of them all.
(Uint32List, int) zigzagDeltas(Uint8List input, int width) {
  final values = Uint32List(input.length ~/ width - 1);
  final union = switch (width) {
    1 => _zigzagDeltas(input, values, 0xff),
    2 => _zigzagDeltas(words16(input), values, 0xffff),
    _ => _zigzagDeltas(words32(input), values, 0xffffffff),
  };
  return (values, union);
}

// Each caller passes one list class, so each inlined copy of these loops
// reads and writes one typed list directly.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _zigzagDeltas(List<int> words, Uint32List values, int mask) {
  final shift = mask.bitLength - 1;
  var union = 0;
  var prev = words[0];
  for (var i = 0; i < values.length; i++) {
    final value = words[i + 1];
    final difference = (value - prev) & mask;
    // ZigZag without a branch: 2d for d >= 0, -2d - 1 for d < 0.
    final z = ((difference << 1) ^ -(difference >>> shift)) & mask;
    values[i] = z;
    union |= z;
    prev = value;
  }
  return union;
}

/// The difference of each byte of [input] from the one before, modulo 256.
/// [input] holds at least one byte.
Uint8List byteDeltas(Uint8List input) {
  final out = Uint8List(input.length - 1);
  var prev = input[0];
  for (var i = 0; i < out.length; i++) {
    final value = input[i + 1];
    out[i] = value - prev;
    prev = value;
  }
  return out;
}

/// The smallest and largest signed difference between consecutive
/// integers of [width] bytes, 1, 2 or 4, among the first [count] + 1 in
/// [input].
(int, int) deltaRange(Uint8List input, int width, int count) => switch (width) {
      1 => _deltaRange(input, count, 0xff),
      2 => _deltaRange(words16(input), count, 0xffff),
      _ => _deltaRange(words32(input), count, 0xffffffff),
    };

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
(int, int) _deltaRange(List<int> words, int count, int mask) {
  final shift = mask.bitLength - 1;
  var prev = words[0];
  var lo = 0, hi = 0;
  for (var i = 1; i <= count; i++) {
    final value = words[i];
    final difference = (value - prev) & mask;
    // Negative when the top bit is set.
    final signed = difference - (difference >>> shift) * (mask + 1);
    if (i == 1 || signed < lo) {
      lo = signed;
    }
    if (i == 1 || signed > hi) {
      hi = signed;
    }
    prev = value;
  }
  return (lo, hi);
}

/// Each difference between consecutive integers of [width] bytes, 1, 2 or
/// 4, in [input], minus [min], modulo the size of an integer.
Uint32List offsetDeltas(Uint8List input, int width, int min) {
  final values = Uint32List(input.length ~/ width - 1);
  switch (width) {
    case 1:
      _offsetDeltas(input, values, min, 0xff);
    case 2:
      _offsetDeltas(words16(input), values, min, 0xffff);
    default:
      _offsetDeltas(words32(input), values, min, 0xffffffff);
  }
  return values;
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _offsetDeltas(List<int> words, Uint32List values, int min, int mask) {
  var prev = words[0];
  for (var i = 0; i < values.length; i++) {
    final value = words[i + 1];
    values[i] = (value - prev - min) & mask;
    prev = value;
  }
}

/// [values], each below 2^(8 * [width]), as little-endian integers of
/// [width] bytes, 2 or 4.
Uint8List narrowWords(Uint32List values, int width) {
  final n = values.length;
  if (width == 4) {
    return Uint8List.view(values.buffer, values.offsetInBytes, n * 4);
  }
  final out = Uint16List(n);
  for (var i = 0; i < n; i++) {
    out[i] = values[i];
  }
  return Uint8List.view(out.buffer);
}

/// Undoes delta encoding on [data], integers of [width] bytes: returns
/// [first], then each running sum of [data] starting from [first], or from
/// zero when [first] is empty.
Uint8List undoDelta(Uint8List data, int width, Uint8List first) {
  final out = Uint8List(first.length + data.length)..setAll(0, first);
  if (width == 8) {
    _undoDelta64(words32(data), words32(out), first.length >>> 2);
    return out;
  }
  switch (width) {
    case 1:
      _undoDelta(data, out, first.length, 0xff);
    case 2:
      _undoDelta(words16(data), words16(out), first.length >>> 1, 0xffff);
    default:
      _undoDelta(words32(data), words32(out), first.length >>> 2, 0xffffffff);
  }
  return out;
}

// 64-bit integers as pairs of 32-bit words, low first, which stay exact
// on JS: the carry comes from the sum of the low words.
void _undoDelta64(Uint32List data, Uint32List out, int skip) {
  var lo = skip == 0 ? 0 : out[0], hi = skip == 0 ? 0 : out[1];
  for (var i = 0; i < data.length; i += 2) {
    final sum = lo + data[i];
    lo = sum & 0xffffffff;
    hi = (hi + data[i + 1] + (sum > 0xffffffff ? 1 : 0)) & 0xffffffff;
    out[i + skip] = lo;
    out[i + skip + 1] = hi;
  }
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _undoDelta(List<int> data, List<int> out, int skip, int mask) {
  var prev = skip == 0 ? 0 : out[0];
  for (var i = 0; i < data.length; i++) {
    prev = (prev + data[i]) & mask;
    out[i + skip] = prev;
  }
}

/// Undoes the ZigZag encoding of [data], integers of [width] bytes: 1, 2,
/// 4 or 8.
Uint8List undoZigzag(Uint8List data, int width) {
  final out = Uint8List(data.length);
  if (width == 8) {
    _undoZigzag64(words32(data), words32(out));
    return out;
  }
  switch (width) {
    case 1:
      _undoZigzag(data, out, 0xff);
    case 2:
      _undoZigzag(words16(data), words16(out), 0xffff);
    default:
      _undoZigzag(words32(data), words32(out), 0xffffffff);
  }
  return out;
}

// 64-bit integers as pairs of 32-bit words, low first.
void _undoZigzag64(Uint32List data, Uint32List out) {
  for (var i = 0; i < data.length; i += 2) {
    final lo = data[i], hi = data[i + 1];
    final sign = -(lo & 1) & 0xffffffff;
    out[i] = ((lo >>> 1) | (hi & 1) * 0x80000000) ^ sign;
    out[i + 1] = (hi >>> 1) ^ sign;
  }
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _undoZigzag(List<int> data, List<int> out, int mask) {
  for (var i = 0; i < data.length; i++) {
    final v = data[i];
    out[i] = ((v >>> 1) ^ -(v & 1)) & mask;
  }
}
