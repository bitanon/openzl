// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import 'plan.dart';

/// Writes [block] as [plan] stores it, then, with [checksum], the checksums
/// of its content and of what was written.
Uint8List writeBlock(Uint8List block, Plan plan, {required bool checksum}) {
  final size = plan.prefix.length + plan.data.length;
  final out = Uint8List(size + (checksum ? 8 : 0))
    ..setAll(0, plan.prefix)
    ..setAll(plan.prefix.length, plan.data);
  if (checksum) {
    final words = ByteData.sublistView(out);
    words.setUint32(size, hash32(block), Endian.little);
    final written = Uint8List.sublistView(out, 0, size + 4);
    words.setUint32(size + 4, hash32(written), Endian.little);
  }
  return out;
}
