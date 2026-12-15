// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Rebuilds 32-bit integers from their [codes] and the [extra] bits read
/// after each, least significant first, and returns them little-endian.
///
/// For offsets, code `c` stands for `2^c` plus `c` extra bits. For
/// [lengths], codes below 16 are the value itself, and code `c` from 16
/// stands for `2^(c-12)` plus `c-12` extra bits. Bits left over at the end
/// are ignored.
Uint8List dequantize(Uint8List codes, Uint8List extra, bool lengths) {
  final out = Uint8List(codes.length * 4);
  final end = extra.length * 8;
  final last = lengths ? 43 : 31;
  var pos = 0;
  for (var i = 0, o = 0; i < codes.length; i++, o += 4) {
    final code = codes[i];
    if (code > last) {
      throw const FormatException('Invalid quantized code');
    }
    if (lengths && code < 16) {
      out[o] = code;
      continue;
    }
    final bits = lengths ? code - 12 : code;
    if (pos + bits > end) {
      throw const FormatException('Truncated quantized bits');
    }
    // At most 16 bits at a time keep the integers small on the web.
    var value = 1 << bits;
    if (bits > 16) {
      value +=
          _bits(extra, pos, 16) + _bits(extra, pos + 16, bits - 16) * 0x10000;
    } else if (bits != 0) {
      value += _bits(extra, pos, bits);
    }
    pos += bits;
    out[o] = value;
    out[o + 1] = value >>> 8;
    out[o + 2] = value >>> 16;
    out[o + 3] = value >>> 24;
  }
  return out;
}

// The [count] bits, at most 16, at bit [pos] of [data], which holds them.
int _bits(Uint8List data, int pos, int count) {
  final j = pos >>> 3;
  var word = data[j];
  if (j + 1 < data.length) {
    word |= data[j + 1] << 8;
    if (j + 2 < data.length) {
      word |= data[j + 2] << 16;
    }
  }
  return (word >>> (pos & 7)) & ((1 << count) - 1);
}
