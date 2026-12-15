// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Reads the bytes of a frame in order. Reading past the end throws
/// [FormatException].
final class ByteReader {
  /// Reads [data] from its start.
  ByteReader(this.data);

  /// The bytes being read.
  final Uint8List data;

  /// The position of the next byte to read.
  int pos = 0;

  /// Reads one byte.
  int byte() {
    if (pos == data.length) {
      throw const FormatException('Truncated OpenZL frame');
    }
    return data[pos++];
  }

  /// Reads [size] bytes as a view of [data].
  Uint8List take(int size) {
    final start = pos;
    if (size > data.length - start) {
      throw const FormatException('Truncated OpenZL frame');
    }
    pos += size;
    return Uint8List.sublistView(data, start, pos);
  }

  /// Skips [size] bytes and returns the position of the first.
  int skip(int size) {
    final start = pos;
    if (size > data.length - start) {
      throw const FormatException('Truncated OpenZL frame');
    }
    pos += size;
    return start;
  }

  /// Reads a little-endian 32-bit integer.
  int read32() {
    final p = pos;
    if (data.length - p < 4) {
      throw const FormatException('Truncated OpenZL frame');
    }
    pos = p + 4;
    return data[p] |
        (data[p + 1] << 8) |
        (data[p + 2] << 16) |
        (data[p + 3] << 24);
  }

  /// Reads an unsigned varint of at most 32 bits.
  int varint() {
    var value = 0;
    for (var shift = 0;; shift += 7) {
      final b = byte();
      if (shift == 28 && b > 15) {
        throw const FormatException('Oversized varint');
      }
      value |= (b & 127) << shift;
      if (b < 128) {
        return value;
      }
    }
  }

  /// Reads an unsigned varint of at most ten bytes as its low and high 32
  /// bits, which stay exact on JS. As in the C library, bits past the 64th
  /// are dropped.
  (int, int) varint64() {
    var lo = 0, hi = 0;
    for (var shift = 0;; shift += 7) {
      final b = byte(), v = b & 127;
      if (shift < 32) {
        lo = (lo | v << shift) & 0xffffffff;
        if (shift > 25) {
          hi = v >>> (32 - shift);
        }
      } else if (shift > 63) {
        throw const FormatException('Oversized varint');
      } else {
        hi = (hi | v << (shift - 32)) & 0xffffffff;
      }
      if (b < 128) {
        return (lo, hi);
      }
    }
  }

  /// Reads [count] bytes that must be zero: flags of graph features this
  /// decoder does not support.
  void zeros(int count) {
    for (var i = 0; i < count; i++) {
      if (byte() != 0) {
        throw const FormatException('Unsupported OpenZL graph');
      }
    }
  }
}

/// Reads a transform [header] that holds one nonzero varint.
int headerValue(Uint8List header) {
  final r = ByteReader(header);
  final value = r.varint();
  if (value == 0 || r.pos != header.length) {
    throw const FormatException('Invalid transform parameter');
  }
  return value;
}
