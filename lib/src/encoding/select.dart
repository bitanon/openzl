// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/lz4.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/writer.dart';
import '../graph.dart';
import 'backend.dart';
import 'numeric.dart';
import 'plan.dart';

/// Chooses how to store [src], one block, with [graph]. [width] is the
/// record width for [OpenZLGraph.transpose] and [level] the Zstandard
/// level.
Plan choosePlan(Uint8List src, OpenZLGraph graph, int width, [int level = 3]) {
  if (src.isEmpty) {
    return Plan(src);
  }
  return switch (graph) {
    OpenZLGraph.auto => _autoPlan(src, 8, level),
    OpenZLGraph.store => Plan(src),
    OpenZLGraph.bitpack => _bitpackPlan(src, scanBytes(src).$1),
    OpenZLGraph.delta32 => deltaPlan(src, 4)!,
    OpenZLGraph.transpose => _recordPlan(src, width, level),
    OpenZLGraph.lz4 => _lz4Plan(src),
    OpenZLGraph.zstd =>
      Plan(compressZstd(src, level), [(TransformId.zstd, const [])]),
  };
}

// Compares candidate sizes, headers included, and keeps the smallest, of
// at most [maxNodes] nodes. Zstandard compresses at [level].
Plan _autoPlan(Uint8List src, int maxNodes, int level) {
  final n = src.length;
  final stored = Plan(src);
  if (n <= 8) {
    return stored;
  }
  final (bits, same) = scanBytes(src);
  if (same) {
    final constant = Plan(src.sublist(0, 1), [
      (TransformId.constant, varint(n)),
    ]);
    return constant.size < stored.size ? constant : stored;
  }
  // Bound the other candidates by the cheapest known block. Repeated
  // patterns can make this substantially smaller than even one bit/byte.
  final lz = stored.size > 20 ? _lz4Plan(src) : null;
  final budget = min(stored.size, lz?.size ?? stored.size);
  var best = stored;
  if (bits < 8 && n * bits <= budget * 8) {
    final packed = _bitpackPlan(src, bits);
    if (packed.size < best.size) {
      best = packed;
    }
  }
  if (n >= 32) {
    for (final width in const [4, 2, 1, 8]) {
      // A plan that compresses 16 times leaves little for another width.
      if (best.size * 16 <= n) {
        break;
      }
      // Below 64 bytes, the headers of 8-byte deltas outweigh their gain.
      if (n % width != 0 || (width == 8 && n < 64)) {
        continue;
      }
      final plan = numericPlan(src, width, min(budget, best.size));
      if (plan != null && plan.size < best.size) {
        best = plan;
      }
    }
  }
  if (lz != null && lz.size < best.size) {
    best = lz;
  }
  // Zstandard, unless the cheaper plans already compress 16 times or to
  // fewer bytes than its setup time is worth.
  if (n >= zstdMinimum && best.size * 16 > n && best.size >= 128) {
    best = zstdPlan(src, best.size, maxNodes, level) ?? best;
  }
  return best;
}

// Packs the bytes of [src] in as few bits as the largest needs.
Plan _bitpackPlan(Uint8List src, int bits) => Plan(pack(src, bits), [
      (TransformId.packBytes, packHeader(src.length, bits, 1)),
    ]);

// Groups the records of [width] bytes in [src] by byte position, then
// stores the result with [_autoPlan], in the 5 nodes the 8 of a block
// leave.
Plan _recordPlan(Uint8List src, int width, int level) {
  final next = _autoPlan(transposeBytes(src, width), 5, level);
  return Plan(next.data, [
    ...next.nodes,
    (TransformId.fromStruct, varint(src.length ~/ width)),
    (TransformId.transpose, const []),
    (TransformId.toStruct, const []),
  ]);
}

// Compresses [src] with LZ4.
Plan _lz4Plan(Uint8List src) =>
    Plan(compressLz4(src), [(TransformId.lz4, varint(src.length))]);
