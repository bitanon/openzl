// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import '../core/limits.dart';
import '../core/reader.dart';
import 'header.dart';
import 'nodes.dart';
import 'restore.dart';

/// Reads a block of [frame] and returns its bytes, at most [remaining], or
/// null at the end of a frame of version 21 or later. Older frames hold one
/// block.
Uint8List? readBlock(
  ByteReader r,
  FrameHeader frame,
  int remaining,
  WorkBudget budget,
) {
  final version = frame.version;
  final modern = version >= 21;
  final start = modern ? r.pos : 0;
  final count = version == 8 ? r.byte() : r.varint();
  if (modern && count == 0) {
    return null;
  }
  final n = modern ? count - 1 : count;
  final streams = version == 8 ? r.byte() : r.varint();
  final flags = modern ? frame.flags : r.byte();
  if (streams != 1 || n > 64 || (!modern && flags > 3)) {
    throw const FormatException('Unsupported block layout');
  }
  final nodes = readNodes(r, n, version);
  final length = r.varint();
  final headers = [for (final (_, size) in nodes) r.take(size)];
  final payload = r.take(length);
  final content = flags & 1 == 0 ? null : r.read32();
  if (flags & 2 != 0) {
    final compressed = Uint8List.sublistView(r.data, start, r.pos);
    if (hash32(compressed) != r.read32()) {
      throw const FormatException('Invalid block checksum');
    }
  }
  final block = restoreBlock(
    payload,
    nodes,
    headers,
    version,
    remaining,
    budget,
  );
  checkOutputSize(block.length, remaining);
  if (content != null && content != hash32(block)) {
    throw const FormatException('Invalid content checksum');
  }
  // A stored block, or one only relabeled, views the frame, which may be
  // the caller's input.
  return identical(block, payload) ? Uint8List.fromList(block) : block;
}
