// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Eight bytes a step on the VM and dart2wasm. dart2js, whose bitwise
// operations take 32 bits, takes the four bytes a step of
// `repeats_web.dart`; the test that compares the two runs on the VM.

import 'dart:typed_data';

import 'repeats_web.dart' as web;

// True only on dart2js. Every compiler folds it, so each keeps one path.
const _web = identical(1, 1.0);

/// How many bytes of [bytes] from [from] to [to] equal the byte [lag]
/// before them. The range is a multiple of 8 bytes and at most 2040.
int repeats(ByteData bytes, int from, int to, int lag) =>
    _web ? web.repeats(bytes, from, to, lag) : _repeats(bytes, from, to, lag);

int _repeats(ByteData bytes, int from, int to, int lag) {
  // Products, since dart2js rejects a literal of 64 bits.
  const low = 0x7f7f7f7f * 0x100000001, pairs = 0x00ff00ff * 0x100000001;
  // The matches at each position modulo 8, a byte each: at most 255 steps.
  var sums = 0;
  for (var i = from; i < to; i += 8) {
    final x = bytes.getUint64(i, Endian.little) ^
        bytes.getUint64(i - lag, Endian.little);
    // The top bit of each byte of x that is zero; no carry leaves a byte.
    sums += ~(((x & low) + low) | x | low) >>> 7;
  }
  sums = (sums & pairs) + ((sums >>> 8) & pairs);
  return (sums * (0x00010001 * 0x100000001)) >>> 48;
}
