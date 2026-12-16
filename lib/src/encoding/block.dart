// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import 'plan.dart';

/// Writes [block] as [plan] stores it, then, with [checksum], the checksums
/// of its content and of what was written. With [frameHeader], write the
/// complete single-block frame, including its final zero, in one buffer.
Uint8List writeBlock(
  Uint8List block,
  Plan plan, {
  required bool checksum,
  List<int> frameHeader = const [],
}) {
  final start = frameHeader.length;
  final end = start + plan.size;
  final out = Uint8List(end + (checksum ? 8 : 0) + (start == 0 ? 0 : 1))
    ..setAll(0, frameHeader)
    ..setAll(start, plan.prefix);
  var p = start + plan.prefix.length;
  if (plan.join == null) {
    // A chain stores one stream.
    out.setAll(p, plan.data);
  } else {
    for (final stream in plan.stored) {
      out.setAll(p, stream);
      p += stream.length;
    }
  }
  if (checksum) {
    final words = ByteData.sublistView(out);
    words.setUint32(end, hash32(block), Endian.little);
    final written = Uint8List.sublistView(out, start, end + 4);
    words.setUint32(end + 4, hash32(written), Endian.little);
  }
  return out;
}
