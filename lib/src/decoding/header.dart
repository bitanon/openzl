// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/reader.dart';

/// What a frame header declares: the version, the flags and the size of the
/// decoded content.
typedef FrameHeader = ({int version, int flags, int size});

/// Reads the frame header, up to the first block, and checks the declared
/// size against [limit]. Before version 21 the flags are in each block, and
/// the frame's are zero.
FrameHeader readHeader(ByteReader r, int limit) {
  final version = r.read32() - magic;
  if (version < 8 || version > formatVersion) {
    throw const FormatException('Invalid OpenZL magic or version');
  }
  final modern = version >= 21;
  final flags = modern ? r.byte() : 0;
  if (flags > (version >= 22 ? 7 : 3)) {
    throw const FormatException('Unsupported frame flags');
  }
  if (version >= 14 && r.byte() != (modern ? 1 : 0)) {
    throw const FormatException('Expected a single serial input');
  }
  final size = modern ? r.varint() - 1 : r.read32();
  if (size < 0) {
    throw const FormatException('Unknown output size');
  }
  checkOutputSize(size, limit);
  if (flags & 4 != 0) {
    final length = r.varint();
    if (length > 10000) {
      throw const FormatException('Comment too long');
    }
    r.take(length);
  }
  if (flags & 2 != 0 &&
      (hash32(Uint8List.sublistView(r.data, 0, r.pos)) & 255) != r.byte()) {
    throw const FormatException('Invalid header checksum');
  }
  return (version: version, flags: flags, size: size);
}
