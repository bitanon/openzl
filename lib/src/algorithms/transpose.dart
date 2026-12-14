// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

/// Groups the bytes of [data], records of [width] bytes, by position: the
/// first byte of every record, then the second, and so on.
///
/// The same call undoes it with the number of records as [width].
Uint8List transposeBytes(Uint8List data, int width) {
  final out = Uint8List(data.length);
  var p = 0;
  for (var column = 0; column < width; column++) {
    for (var i = column; i < data.length; i += width) {
      out[p++] = data[i];
    }
  }
  return out;
}
