// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Reads a bitstream from its end, as FSE and Huffman streams are read:
/// the last byte holds a 1 bit just above the last bit written, and the
/// bits come out in the reverse order of writing. Bits past the start read
/// as zeros.
final class BackwardBits {
  /// Reads the bytes of a list from a start to an end position. Throws
  /// [FormatException] if there are none or the last one is zero.
  BackwardBits(this._data, this._start, this._end)
      : left = _end > _start && _data[_end - 1] != 0
            ? 8 * (_end - 1 - _start) + _data[_end - 1].bitLength - 1
            : throw const FormatException('Invalid entropy bitstream');

  final Uint8List _data;
  final int _start, _end;

  /// The number of bits not read yet; negative once reads pass the start.
  int left;

  /// The next [count] bits, at most 24, without consuming them.
  int peek(int count) {
    final low = left - count;
    if (low >= 0) {
      return _bits(low, count);
    }
    return left > 0 ? _bits(0, left) << -low : 0;
  }

  /// Reads [count] bits, at most 24.
  int read(int count) {
    final value = peek(count);
    left -= count;
    return value;
  }

  // The [count] bits from bit [pos] of the stream; they are all in it.
  int _bits(int pos, int count) {
    final data = _data, end = _end;
    var p = _start + (pos >>> 3);
    var word = data[p];
    if (++p < end) {
      word |= data[p] << 8;
      if (++p < end) {
        word |= data[p] << 16;
        if (++p < end) {
          word |= data[p] << 24;
        }
      }
    }
    return (word >>> (pos & 7)) & ((1 << count) - 1);
  }
}
