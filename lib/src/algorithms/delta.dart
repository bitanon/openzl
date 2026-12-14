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

/// The ZigZag-encoded difference of each integer of [width] bytes in
/// [input] from the one before, and the bitwise OR of them all.
(Uint32List, int) zigzagDeltas(Uint8List input, int width) {
  final count = input.length ~/ width - 1;
  final bytes = ByteData.sublistView(input);
  final mask = wordMask(width);
  final values = Uint32List(count);
  var prev = readWord(bytes, 0, width);
  var union = 0;
  for (var i = 0; i < count; i++) {
    final value = readWord(bytes, (i + 1) * width, width);
    final z = zigzag((value - prev) & mask, mask);
    values[i] = z;
    union |= z;
    prev = value;
  }
  return (values, union);
}

/// Undoes delta encoding on [data], integers of [width] bytes: returns
/// [first], then each running sum of [data] starting from [first], or from
/// zero when [first] is empty.
Uint8List undoDelta(Uint8List data, int width, Uint8List first) {
  final out = Uint8List(first.length + data.length);
  final src = ByteData.sublistView(data);
  final dst = ByteData.sublistView(out);
  var prev = 0;
  if (first.isNotEmpty) {
    out.setAll(0, first);
    prev = readWord(dst, 0, width);
  }
  for (var i = 0; i < data.length; i += width) {
    prev = (prev + readWord(src, i, width)) & 0xffffffff;
    writeWord(dst, i + first.length, width, prev);
  }
  return out;
}

/// Undoes the ZigZag encoding of [data], integers of [width] bytes.
Uint8List undoZigzag(Uint8List data, int width) {
  final out = Uint8List(data.length);
  final src = ByteData.sublistView(data);
  final dst = ByteData.sublistView(out);
  for (var i = 0; i < data.length; i += width) {
    final v = readWord(src, i, width);
    writeWord(dst, i, width, (v >>> 1) ^ -(v & 1));
  }
  return out;
}
