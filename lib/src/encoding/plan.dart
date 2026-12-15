// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../core/format.dart';
import '../core/writer.dart';

/// One transform of a plan: its ID and private header.
typedef PlanNode = (int id, List<int> header);

/// How the encoder stores one block: a linear graph of standard transforms
/// and the stream it leaves.
///
/// The nodes are in decoder order: the transform the encoder applies first
/// comes last. Each node consumes one stream and emits one, so each
/// regenerated stream has distance one, encoded as zero.
final class Plan {
  /// A plan that stores [data] after the transforms in [nodes].
  Plan(this.data, [this.nodes = const []]);

  /// The stream the block stores.
  final Uint8List data;

  /// The transforms, in the order the decoder undoes them.
  final List<PlanNode> nodes;

  /// The bytes of the block before [data]: the graph, the size of [data]
  /// and the private headers.
  late final Uint8List prefix = _prefix();

  /// The size of the block, without checksums. Counted without writing the
  /// [prefix], which only the chosen plan needs.
  late final int size = _prefixSize() + data.length;

  int _prefixSize() {
    final n = nodes.length;
    // The node and stream counts, and the size of [data].
    var size = 2 + varintSize(data.length);
    if (n > 0) {
      // Custom IDs, IDs, header flags, the two empty bitmaps and distances.
      size += 4 + packedSize(n, 7) + packedSize(n, n.bitLength);
    }
    for (final (_, header) in nodes) {
      if (header.isNotEmpty) {
        size += varintSize(header.length - 1) + header.length;
      }
    }
    return size;
  }

  Uint8List _prefix() {
    final n = nodes.length;
    final out = Uint8List(size - data.length)
      ..[0] = n + 1
      ..[1] = 1;
    var p = 2;
    if (n > 0) {
      p++; // No custom IDs.
      final ids = Uint8List(n);
      var flags = 0;
      for (var i = 0; i < n; i++) {
        ids[i] = nodes[i].$1;
        if (nodes[i].$2.isNotEmpty) {
          flags |= 1 << i;
        }
      }
      out.setAll(p, pack(ids, 7));
      p += packedSize(n, 7);
      out[p++] = flags;
      for (final (_, header) in nodes) {
        if (header.isNotEmpty) {
          p = _putVarint(out, p, header.length - 1);
        }
      }
      // No variable outputs or multi-input nodes, and distances of zero.
      p += 2 + packedSize(n, n.bitLength);
    }
    p = _putVarint(out, p, data.length);
    for (final (_, header) in nodes) {
      out.setAll(p, header);
      p += header.length;
    }
    return out;
  }
}

// Writes [n] as a varint at [p] of [out] and returns the position after it.
int _putVarint(Uint8List out, int p, int n) {
  while (n >= 128) {
    out[p++] = 128 | (n & 127);
    n >>>= 7;
  }
  out[p++] = n;
  return p;
}
