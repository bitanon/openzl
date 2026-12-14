// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/reader.dart';

/// Compresses [src] into one LZ4 block.
///
/// The final five bytes are literals and the final match must start at
/// least twelve bytes before the end of the block.
Uint8List compressLz4(Uint8List src) {
  final n = src.length;
  final out = Uint8List(n + n ~/ 255 + 16);
  var p = 0;
  var anchor = 0;
  if (n >= 13) {
    final words = ByteData.sublistView(src);
    final bits = n.bitLength.clamp(8, 16);
    final table = Uint32List(1 << bits);
    var misses = 0;
    var i = 0;
    while (i <= n - 12) {
      final word = words.getUint32(i, Endian.little);
      // A 20-bit multiplier keeps the product exact on dart2js.
      final slot = ((word * 0x9e377) & 0xffffffff) >>> (32 - bits);
      final prev = table[slot] - 1;
      table[slot] = i + 1;
      if (prev < 0 ||
          i - prev > 65535 ||
          words.getUint32(prev, Endian.little) != word) {
        i += 1 + (misses++ >>> 6);
        continue;
      }
      misses = 0;
      final offset = i - prev;
      while (i > anchor && i > offset && src[i - 1] == src[i - offset - 1]) {
        i--;
      }
      final literals = i - anchor;
      final start = i;
      i += 4;
      while (i <= n - 9 && words.getUint32(i) == words.getUint32(i - offset)) {
        i += 4;
      }
      while (i < n - 5 && src[i] == src[i - offset]) {
        i++;
      }
      final extra = i - start - 4;
      out[p++] =
          (literals < 15 ? literals << 4 : 240) | (extra < 15 ? extra : 15);
      if (literals >= 15) {
        p = _writeLength(out, p, literals - 15);
      }
      out.setRange(p, p + literals, src, anchor);
      p += literals;
      out[p++] = offset & 255;
      out[p++] = offset >>> 8;
      if (extra >= 15) {
        p = _writeLength(out, p, extra - 15);
      }
      anchor = i;
    }
  }
  final tail = n - anchor;
  out[p++] = tail < 15 ? tail << 4 : 240;
  if (tail >= 15) {
    p = _writeLength(out, p, tail - 15);
  }
  out.setRange(p, p + tail, src, anchor);
  return Uint8List.sublistView(out, 0, p + tail);
}

/// Decompresses the LZ4 block [data] into exactly [size] bytes.
Uint8List decompressLz4(Uint8List data, int size) {
  if (size > data.length * 255) {
    throw const FormatException('Invalid LZ4 size');
  }
  final r = ByteReader(data);
  final out = Uint8List(size);
  var p = 0;
  while (true) {
    final token = r.byte();
    final literals = _readLength(r, token >>> 4);
    if (literals > size - p || literals > data.length - r.pos) {
      throw const FormatException('Invalid LZ4 literals');
    }
    out.setRange(p, p + literals, data, r.pos);
    r.pos += literals;
    p += literals;
    if (r.pos == data.length) {
      if (p != size || (p > literals && literals < 5)) {
        throw const FormatException('Invalid LZ4 tail');
      }
      return out;
    }
    final offset = r.byte() | (r.byte() << 8);
    final length = _readLength(r, token & 15) + 4;
    if (offset == 0 || offset > p || size - p < 12 || length > size - p - 5) {
      throw const FormatException('Invalid LZ4 match');
    }
    // Overlapping matches repeat the bytes just written. Double the
    // available prefix each time to expand long runs in logarithmic steps.
    final end = p + length;
    final start = p - offset;
    while (p < end) {
      final next = p + (p - start);
      final stop = next < end ? next : end;
      out.setRange(p, stop, out, start);
      p = stop;
    }
  }
}

// Writes the rest of a length past the token's 15, and returns the position.
int _writeLength(Uint8List out, int pos, int value) {
  while (value >= 255) {
    out[pos++] = 255;
    value -= 255;
  }
  out[pos++] = value;
  return pos;
}

// Reads the rest of a length whose token part is [length].
int _readLength(ByteReader r, int length) {
  if (length == 15) {
    int b;
    do {
      b = r.byte();
      length += b;
    } while (b == 255);
  }
  return length;
}
