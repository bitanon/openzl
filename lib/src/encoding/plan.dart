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
  late final List<int> prefix = _prefix();

  /// The size of the block, without checksums.
  int get size => prefix.length + data.length;

  List<int> _prefix() {
    final n = nodes.length;
    final out = [n + 1, 1];
    if (n > 0) {
      out.add(0); // No custom IDs.
      out.addAll(pack([for (final (id, _) in nodes) id], 7));
      var flags = 0;
      for (var i = 0; i < n; i++) {
        if (nodes[i].$2.isNotEmpty) {
          flags |= 1 << i;
        }
      }
      out.add(flags);
      for (final (_, header) in nodes) {
        if (header.isNotEmpty) {
          writeVarint(out, header.length - 1);
        }
      }
      out.addAll([0, 0]); // No variable outputs or multi-input nodes.
      out.addAll(List<int>.filled(packedSize(n, n.bitLength), 0));
    }
    writeVarint(out, data.length);
    for (final (_, header) in nodes) {
      out.addAll(header);
    }
    return out;
  }
}
