// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import '../algorithms/bitpack.dart';
import '../algorithms/lz4.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/writer.dart';
import '../graph.dart';
import 'numeric.dart';
import 'plan.dart';

/// Chooses how to store [src], one block, with [graph]. [width] is the
/// record width for [OpenZLGraph.transpose].
Plan choosePlan(Uint8List src, OpenZLGraph graph, int width) {
  if (src.isEmpty) {
    return Plan(src);
  }
  return switch (graph) {
    OpenZLGraph.auto => _autoPlan(src),
    OpenZLGraph.store => Plan(src),
    OpenZLGraph.bitpack => _bitpackPlan(src),
    OpenZLGraph.delta32 => deltaPlan(src, 4)!,
    OpenZLGraph.transpose => _recordPlan(src, width),
    OpenZLGraph.lz4 => _lz4Plan(src),
    OpenZLGraph.zstd => Plan(compressZstd(src), [(TransformId.zstd, const [])]),
  };
}

// Compares candidate sizes, headers included, and keeps the smallest.
Plan _autoPlan(Uint8List src) {
  final n = src.length;
  final stored = Plan(src);
  if (n <= 8) {
    return stored;
  }
  var union = 0, same = true;
  for (var i = 0; i < n; i++) {
    final b = src[i];
    union |= b;
    if (b != src[0]) {
      same = false;
    }
    if (!same && union >= 128) {
      break;
    }
  }
  if (same) {
    final constant = Plan(src.sublist(0, 1), [
      (TransformId.constant, varint(n)),
    ]);
    return constant.size < stored.size ? constant : stored;
  }
  // Bound the other candidates by the cheapest known block. Repeated
  // patterns can make this substantially smaller than even one bit/byte.
  final lz = stored.size > 20 ? _lz4Plan(src) : null;
  final budget = lz != null && lz.size < stored.size ? lz.size : stored.size;
  var best = stored;
  // The bytes differ, so their union is not zero.
  final bits = union.bitLength;
  if (bits < 8 && n * bits <= budget * 8) {
    final packed = _bitpackPlan(src);
    if (packed.size < best.size) {
      best = packed;
    }
  }
  if (n >= 32) {
    for (final width in const [4, 2, 1]) {
      if (n % width != 0) {
        continue;
      }
      final plan = numericPlan(src, width, budget);
      if (plan != null && plan.size < best.size) {
        best = plan;
      }
    }
  }
  return lz != null && lz.size < best.size ? lz : best;
}

// Packs the bytes of [src] in as few bits as the largest needs.
Plan _bitpackPlan(Uint8List src) {
  var union = 0;
  for (final b in src) {
    union |= b;
  }
  final bits = union == 0 ? 1 : union.bitLength;
  return Plan(pack(src, bits), [
    (TransformId.packBytes, packHeader(src.length, bits, 1)),
  ]);
}

// Groups the records of [width] bytes in [src] by byte position, then
// stores the result with [_autoPlan].
Plan _recordPlan(Uint8List src, int width) {
  final next = _autoPlan(transposeBytes(src, width));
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
