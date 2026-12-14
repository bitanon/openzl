// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/format.dart';
import '../core/limits.dart';
import 'delta.dart' show words16, words32;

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
  if (bits <= 24) {
    switch (width) {
      case 1:
        _unpack(src, out, bits);
        return out;
      case 2:
        _unpack(src, words16(out), bits);
        return out;
      case 4:
        _unpack(src, words32(out), bits);
        return out;
    }
  }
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

// Unpacks values of at most 24 bits into [out]: fewer than [bits] bits wait
// in the accumulator before a refill, so it never holds more than 31, exact
// with 32-bit shifts on JS. Each caller passes one list class.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _unpack(Uint8List src, List<int> out, int bits) {
  final mask = (1 << bits) - 1;
  var pos = 0, acc = 0, available = 0;
  for (var i = 0; i < out.length; i++) {
    while (available < bits) {
      acc |= src[pos++] << available;
      available += 8;
    }
    out[i] = acc & mask;
    acc >>>= bits;
    available -= bits;
  }
}
