// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// How many bytes of [bytes] from [from] to [to] equal the byte [lag]
/// before them, four bytes a step. The range is a multiple of 4 bytes and
/// at most 1020.
int repeats(ByteData bytes, int from, int to, int lag) {
  const low = 0x7f7f7f7f;
  // The matches at each position modulo 4, a byte each: at most 255 steps.
  var sums = 0;
  for (var i = from; i < to; i += 4) {
    final x = bytes.getUint32(i, Endian.little) ^
        bytes.getUint32(i - lag, Endian.little);
    // The top bit of each byte of x that is zero; no carry leaves a byte.
    sums += (~(((x & low) + low) | x | low) & 0x80808080) >>> 7;
  }
  return (sums & 255) +
      ((sums >>> 8) & 255) +
      ((sums >>> 16) & 255) +
      ((sums >>> 24) & 255);
}
