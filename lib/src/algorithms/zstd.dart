// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'package:archive/archive.dart' show ZstdDecoder, ZstdEncoder;

import '../core/limits.dart';
import '../core/reader.dart';

/// Compresses [src] at Zstandard [level] into the payload of OpenZL's
/// Zstandard transform: the element width, one, then a Zstandard frame
/// without its magic number.
Uint8List compressZstd(Uint8List src, int level) {
  // The width replaces the Zstandard magic number in OpenZL v9+.
  final frame = ZstdEncoder(level: level).encodeBytes(src);
  frame[3] = 1;
  return Uint8List.sublistView(frame, 3);
}

/// Decodes the Zstandard frame that [r] reads up to its end, writing at
/// most [limit] bytes. Version 8 frames keep the magic number.
Uint8List decodeZstd(ByteReader r, int version, int limit) {
  final start = r.pos;
  if (version == 8 && r.read32() != 0xfd2fb528) {
    throw const FormatException('Invalid Zstandard magic');
  }
  // Require an explicit content size, as the OpenZL decoder does. Validate
  // the block boundaries too, since a Zstd codec may accept multiple frames.
  final flags = r.byte();
  final single = flags & 32 != 0;
  if (!single) {
    r.byte(); // The window descriptor.
  }
  if (flags & 3 != 0 || (!single && flags < 64)) {
    throw const FormatException('Unsupported Zstandard header');
  }
  final size = switch (flags >>> 6) {
    0 => r.byte(),
    1 => 256 + r.byte() + (r.byte() << 8),
    _ => r.read32(),
  };
  if (flags >= 192) {
    r.zeros(4); // The high half of an 8-byte size.
  }
  checkOutputSize(size, limit);
  int block;
  do {
    block = r.byte() | (r.byte() << 8) | (r.byte() << 16);
    r.take((block & 6) == 2 ? 1 : block >>> 3);
  } while (block & 1 == 0);
  if (flags & 4 != 0) {
    r.take(4); // The content checksum.
  }
  if (r.pos != r.data.length) {
    throw const FormatException('Trailing Zstandard data');
  }
  final frame = version == 8
      ? Uint8List.sublistView(r.data, start)
      : (Uint8List(r.data.length - start + 4)
        ..setAll(0, const [40, 181, 47, 253])
        ..setRange(4, r.data.length - start + 4, r.data, start));
  // The decoder stops a block after the declared size, which the limit has
  // checked, and copies an output that fills less than half its buffer.
  // Strict mode reports every data error as a FormatException.
  try {
    return ZstdDecoder().decodeBytes(frame, throwOnError: true);
  } on FormatException {
    throw const FormatException('Corrupt Zstandard payload');
  }
}
