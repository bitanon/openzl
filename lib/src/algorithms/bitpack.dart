// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';

/// Even a stream of zeros needs one bit per value.
int packedBits(int union) => union == 0 ? 1 : union.bitLength;

/// Minimum bit width of a nonempty byte stream, and whether it is constant.
(int bits, bool constant) scanBytes(Uint8List src) {
  final bytes = ByteData.sublistView(src);
  final repeated = src[0] * 0x01010101;
  // Compare four bytes at once, then fold their set bits into the low byte.
  var same = true, union = 0, i = 0;
  for (; i <= src.length - 4; i += 4) {
    final word = bytes.getUint32(i);
    union |= word;
    if (word != repeated) {
      same = false;
    }
    if (!same && union & 0x80808080 != 0) {
      return (8, false);
    }
  }
  union |= union >>> 16;
  union |= union >>> 8;
  for (; i < src.length; i++) {
    union |= src[i];
    if (src[i] != src[0]) {
      same = false;
    }
  }
  return (packedBits(union & 255), same);
}

/// Packs [values] in [bits] bits each.
///
/// OpenZL bit streams run least significant bit first. Spill whole bytes
/// before combining a wide value so no shift needs more than 32 bits on JS.
Uint8List pack(List<int> values, int bits) {
  if (bits == 8 && values is Uint8List) {
    return values;
  }
  if (bits == 32 && values is Uint32List && Endian.host == Endian.little) {
    return Uint8List.sublistView(values);
  }
  final out = Uint8List(packedSize(values.length, bits));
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
  if (bits > width * 8 || count < 0 || packedSize(count, bits) != src.length) {
    throw const FormatException('Invalid packed length');
  }
  checkOutputSize(count * width, limit);
  if (bits == width * 8) {
    return Uint8List.fromList(src);
  }
  final out = Uint8List(count * width);
  // Each value ends with 1 to 8 bits. Only that last piece can change
  // the number of bits carried over to the next value.
  final whole = (bits - 1) ~/ 8;
  final tail = bits - whole * 8;
  final mask = (1 << tail) - 1;
  var pos = 0, available = 0, acc = 0;
  for (var i = 0; i < out.length; i += width) {
    for (var j = 0; j < whole; j++) {
      acc |= src[pos++] << available;
      out[i + j] = acc & 255;
      acc >>>= 8;
    }
    if (available < tail) {
      acc |= src[pos++] << available;
      available += 8;
    }
    out[i + whole] = acc & mask;
    acc >>>= tail;
    available -= tail;
  }
  return out;
}
