// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Rebuilds floats from their [exponents], a byte each, and [signs], their
/// sign bit then fraction, as little-endian records: 3 bytes for float32
/// ([type] 0), 1 for bfloat16 (1) and 2 for float16 (2).
///
/// Like the C decoder, it does not check the bits the format leaves unused:
/// they overlap the sign and the exponent.
Uint8List joinFloats(Uint8List signs, Uint8List exponents, int type) {
  final count = exponents.length;
  if (type == 0) {
    final out = Uint32List(count);
    for (var i = 0, j = 0; i < count; i++, j += 3) {
      final sf = signs[j] | signs[j + 1] << 8 | signs[j + 2] << 16;
      out[i] = (sf & 1) << 31 | exponents[i] << 23 | sf >> 1;
    }
    return out.buffer.asUint8List();
  }
  final out = Uint16List(count);
  if (type == 1) {
    for (var i = 0; i < count; i++) {
      final sf = signs[i];
      out[i] = (sf & 1) << 15 | exponents[i] << 7 | sf >> 1;
    }
  } else {
    for (var i = 0, j = 0; i < count; i++, j += 2) {
      final sf = signs[j] | signs[j + 1] << 8;
      out[i] = (sf & 1) << 15 | exponents[i] << 10 | sf >> 1;
    }
  }
  return out.buffer.asUint8List();
}
