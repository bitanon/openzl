// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import '../core/reader.dart';

/// One transform of a block: its ID and the size of its private header.
typedef Node = (int id, int headerSize);

/// Reads the [count] transforms of a block in a frame of [version].
///
/// Only a linear chain of standard transforms is supported: the flags for
/// custom IDs, variable outputs and multiple inputs must be zero, and every
/// stream distance one, which is written as zero.
List<Node> readNodes(ByteReader r, int count, int version) {
  final bytes = (count + 7) ~/ 8;
  r.zeros(bytes); // Custom IDs.
  final bits = version >= 24 ? 7 : 6;
  final packed = r.take((count * bits + 7) ~/ 8);
  final flags = r.take(bytes);
  final nodes = <Node>[];
  for (var i = 0; i < count; i++) {
    final pos = i * bits;
    final j = pos ~/ 8;
    final word = packed[j] | (j + 1 < packed.length ? packed[j + 1] << 8 : 0);
    final id = (word >>> (pos & 7)) & ((1 << bits) - 1);
    final size = flags[i ~/ 8] & (1 << (i & 7)) == 0 ? 0 : r.varint() + 1;
    nodes.add((id, size));
  }
  r.zeros(bytes); // Variable outputs.
  if (version >= 16) {
    r.zeros(bytes); // Multiple inputs.
  }
  r.zeros((count * count.bitLength + 7) ~/ 8); // All distances are one.
  return nodes;
}
