// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'package:hashlib/hashlib.dart' show xxh3;

/// Low 32 bits of XXH3. On JS a 64-bit digest cannot be represented
/// exactly as a number, so extract the low word from the big-endian bytes.
int hash32(Uint8List data, {bool useBytes = identical(1, 1.0)}) {
  if (useBytes) {
    return ByteData.sublistView(xxh3.convert(data).bytes).getUint32(4);
  }
  return xxh3.codeBytes(data) & 0xffffffff;
}
