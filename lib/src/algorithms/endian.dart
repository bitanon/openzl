// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Reverses the bytes of each element of [width] bytes in [data].
Uint8List swapBytes(Uint8List data, int width) {
  final out = Uint8List(data.length);
  final last = width - 1;
  for (var i = 0; i < data.length; i += width) {
    for (var j = 0; j < width; j++) {
      out[i + j] = data[i + last - j];
    }
  }
  return out;
}
