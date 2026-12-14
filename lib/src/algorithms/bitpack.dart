// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/limits.dart';

/// Packs [values] in [bits] bits each.
///
/// OpenZL bit streams run least significant bit first. Spill whole bytes
/// before combining a wide value so no shift needs more than 32 bits on JS.
Uint8List pack(List<int> values, int bits) {
  final out = Uint8List((values.length * bits + 7) ~/ 8);
  var p = 0, acc = 0, used = 0;
  for (var i = 0; i < values.length; i++) {
    var value = values[i];
    var left = bits;
    while (left > 24) {
      out[p++] = (acc | (value << used)) & 255;
      acc = (value & 255) >>> (8 - used);
      value >>>= 8;
      left -= 8;
    }
    acc |= value << used;
    used += left;
    while (used >= 8) {
      out[p++] = acc & 255;
      used -= 8;
      acc >>>= 8;
    }
  }
  if (used > 0) {
    out[p] = acc;
  }
  return out;
}

/// The header of [count] values packed in [bits] bits each, which unpack to
/// [width] bytes each: the width and bits, then how many whole values the
/// unused bits of the last byte could hold, when not zero.
List<int> packHeader(int count, int bits, int width) {
  final extra = ((8 - (count * bits & 7)) & 7) ~/ bits;
  return [((width.bitLength - 1) << 6) | (bits - 1), if (extra != 0) extra];
}

/// Unpacks [src] as its [header] describes into values of [width] bytes,
/// writing at most [limit] bytes.
Uint8List unpack(Uint8List src, Uint8List header, int width, int limit) {
  final bits = 1 + (header[0] & 63);
  final extra = header.length == 2 ? header[1] : 0;
  final count = src.length * 8 ~/ bits - extra;
  if (bits > width * 8 || count < 0 || (count * bits + 7) ~/ 8 != src.length) {
    throw const FormatException('Invalid packed length');
  }
  checkOutputSize(count * width, limit);
  final out = Uint8List(count * width);
  var pos = 0, available = 0, acc = 0;
  for (var i = 0; i < out.length; i += width) {
    var left = bits;
    var j = i;
    while (left > 0) {
      final take = left > 8 ? 8 : left;
      if (available < take) {
        acc |= src[pos++] << available;
        available += 8;
      }
      out[j++] = acc & ((1 << take) - 1);
      acc >>>= take;
      available -= take;
      left -= take;
    }
  }
  return out;
}
