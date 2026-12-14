// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';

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

/// Packs [values], bytes or 32-bit integers, in [bits] bits each.
///
/// OpenZL bit streams run least significant bit first.
Uint8List pack(List<int> values, int bits) {
  if (values is Uint32List) {
    if (bits == 32 && Endian.host == Endian.little) {
      return Uint8List.sublistView(values);
    }
    return bits > 24 ? _packWide(values, bits) : _pack(values, bits);
  }
  final bytes = values is Uint8List ? values : Uint8List.fromList(values);
  return bits == 8 ? bytes : _pack(bytes, bits);
}

// Values of at most 24 bits: fewer than 8 bits wait in the accumulator, so
// it never holds more than 31, exact with 32-bit shifts on JS. Each caller
// passes one list class, so each inlined copy reads one typed list.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
Uint8List _pack(List<int> values, int bits) {
  final out = Uint8List(packedSize(values.length, bits));
  var p = 0, acc = 0, used = 0;
  for (var i = 0; i < values.length; i++) {
    acc |= values[i] << used;
    used += bits;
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

// Values of 25 to 32 bits spill whole bytes before combining the rest, so
// no shift needs more than 32 bits on JS.
Uint8List _packWide(Uint32List values, int bits) {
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
