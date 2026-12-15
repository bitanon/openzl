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
