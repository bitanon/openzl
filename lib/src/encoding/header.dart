// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../core/checksum.dart';
import '../core/format.dart';
import '../core/writer.dart';

/// The header of a frame of [size] bytes: the magic number and version, the
/// flags, one serial input, the content size and, with [checksum], the
/// header checksum.
List<int> writeHeader(int size, {required bool checksum}) {
  final header = <int>[];
  write32(header, magic + formatVersion);
  header.addAll([checksum ? 3 : 0, 1]);
  writeVarint(header, size + 1);
  if (checksum) {
    header.add(hash32(Uint8List.fromList(header)) & 255);
  }
  return header;
}
