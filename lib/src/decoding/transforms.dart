// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/constant.dart';
import '../algorithms/delta.dart';
import '../algorithms/lz4.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/reader.dart';

/// Undoes a constant: [data], one element of [width] bytes, repeated as
/// many times as [header] says.
Uint8List restoreConstant(
  Uint8List data,
  Uint8List header,
  int width,
  int version,
  int limit,
) {
  if (version < 11) {
    throw const FormatException('Constant requires version 11');
  }
  return expandConstant(data, headerValue(header), width, limit);
}

/// Undoes LZ4. [header] holds the original size.
Uint8List restoreLz4(Uint8List data, Uint8List header, int version, int limit) {
  if (version < 23) {
    throw const FormatException('LZ4 requires version 23');
  }
  final size = headerValue(header);
  checkOutputSize(size, limit);
  return decompressLz4(data, size);
}

/// Undoes Zstandard, transform [id]. [data] starts with the element width.
/// Returns the bytes and their width.
(Uint8List, int) restoreZstd(Uint8List data, int id, int version, int limit) {
  final fixed = id == TransformId.zstdFixed;
  if (fixed && version > 10) {
    throw const FormatException('Obsolete Zstandard transform');
  }
  final r = ByteReader(data);
  final width = r.varint();
  if (width == 0 || (!fixed && width != 1)) {
    throw const FormatException('Invalid Zstandard width');
  }
  return (decodeZstd(r, version, limit), width);
}

/// Undoes bit packing, transform [id], as [header] describes. Returns the
/// bytes and their width.
(Uint8List, int) restoreBitpack(
  Uint8List data,
  Uint8List header,
  int id,
  int limit,
) {
  if (header.isEmpty || header.length > 2) {
    throw const FormatException('Invalid bitpack header');
  }
  final width = 1 << (header[0] >>> 6);
  if (id == TransformId.packBytes && width != 1) {
    throw const FormatException('Invalid byte packing width');
  }
  return (unpack(data, header, width, limit), width);
}

/// Undoes a transposition of [data], elements of [width] bytes. Returns the
/// bytes and their new width: the number of elements.
(Uint8List, int) restoreTranspose(Uint8List data, int width, int limit) {
  checkOutputSize(data.length, limit);
  if (data.isEmpty) {
    return (data, width);
  }
  final records = transposeBytes(data, width);
  return (records, records.length ~/ width);
}

/// Undoes delta on integers of [width] bytes. From version 13 [header]
/// holds the first integer.
Uint8List restoreDelta(
  Uint8List data,
  Uint8List header,
  int width,
  int version,
  int limit,
) {
  final first = version >= 13 && (header.isNotEmpty || data.isNotEmpty);
  if (width > 4 || header.length != (first ? width : 0)) {
    throw const FormatException(
      'Unsupported numeric transform width or header',
    );
  }
  checkOutputSize(data.length + header.length, limit);
  return undoDelta(data, width, header);
}

/// Undoes ZigZag on integers of [width] bytes.
Uint8List restoreZigzag(Uint8List data, int width, int limit) {
  if (width > 4) {
    throw const FormatException(
      'Unsupported numeric transform width or header',
    );
  }
  checkOutputSize(data.length, limit);
  return undoZigzag(data, width);
}
