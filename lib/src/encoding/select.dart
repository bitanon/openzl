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
import 'entropy.dart';
import 'numeric.dart';
import 'plan.dart';
import 'tokens.dart';

/// Chooses how to store [src], one block, with [graph]. [width] is the
/// record width for [OpenZLGraph.transpose] and [level] the Zstandard
/// level.
Plan choosePlan(Uint8List src, OpenZLGraph graph, int width, [int level = 3]) {
  if (src.isEmpty) {
    return Plan(src);
  }
  return switch (graph) {
    OpenZLGraph.auto => _autoPlan(src, _maxNodes, level),
    OpenZLGraph.store => Plan(src),
    OpenZLGraph.bitpack => _bitpackPlan(src, scanBytes(src).$1),
    OpenZLGraph.delta32 => deltaPlan(src, 4)!,
    OpenZLGraph.transpose => _recordPlan(src, width, level),
    OpenZLGraph.lz4 => _lz4Plan(src),
    OpenZLGraph.zstd =>
      Plan(compressZstd(src, level), [(TransformId.zstd, const [])]),
  };
}

// The most transforms a block holds: Meta's decoder takes any number, this
// library's at most 64.
const _maxNodes = 64;

/// Plans one column of a block split by byte position, in at most
/// [maxNodes] nodes, as the automatic graph does at Zstandard [level].
Plan autoColumnPlan(Uint8List column, int maxNodes, int level) =>
    _autoPlan(column, maxNodes, level, column: true);

// Compares candidate sizes, headers included, and keeps the smallest, of
// at most [maxNodes] nodes. Zstandard compresses at [level]. A [column] of
// a split block is not split again.
Plan _autoPlan(
  Uint8List src,
  int maxNodes,
  int level, {
  bool column = false,
}) {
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
  // Numeric plans take up to five nodes. A column holds one byte of each
  // integer.
  if (n >= 32 && maxNodes >= 5) {
    for (final width in column ? const [1] : const [4, 2, 1, 8]) {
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
  // Huffman or FSE, for bytes of uneven frequencies that repeat few
  // strings. They decode slower than the plans above, so they must save a
  // sixteenth, as a whole split did before its columns were planned.
  final target = column ? best.size : best.size - (best.size >>> 4);
  if (n >= (column ? columnEntropyMinimum : entropyMinimum) &&
      maxNodes >= 2 &&
      best.size * 16 > n &&
      entropyMayWin(src, target)) {
    best = entropyPlan(src, byteCounts(src), target) ?? best;
  }
  // Integers that repeat few values: those values and an index into them
  // for each integer. Only a whole block, which has every node free, is
  // tokenized. It adds a pass and a stream to decode, so it must save a
  // sixteenth over every other plan, Zstandard's below included.
  Plan? tokens;
  if (maxNodes == _maxNodes && n >= tokenizeMinimum && best.size * 16 > n) {
    tokens = tokenPlan(
      src,
      best.size - (best.size >>> 4),
      maxNodes,
      (data, nodes, column) => _autoPlan(data, nodes, level, column: column),
    );
  }
  // Zstandard, unless the cheaper plans already compress 16 times or to
  // fewer bytes than its setup time is worth. Beside tokens it wins only if
  // they do not save a sixteenth over it, so only a plan of at most 16/15
  // of their size counts: a tighter bound, which its sample must promise
  // before the whole block is compressed.
  if (n >= zstdMinimum && best.size * 16 > n && best.size >= 128) {
    final reshaped = reshapePlan(
      src,
      best.size,
      maxNodes,
      level,
      (data, nodes) => autoColumnPlan(data, nodes, level),
      integers: !column,
      below: tokens == null ? null : tokens.size + tokens.size ~/ 15 + 1,
    );
    if (reshaped != null &&
        (tokens == null ||
            tokens.size >= reshaped.size - (reshaped.size >>> 4))) {
      return reshaped;
    }
  }
  return tokens ?? best;
}

// Packs the bytes of [src] in as few bits as the largest needs.
Plan _bitpackPlan(Uint8List src, int bits) => Plan(pack(src, bits), [
      (TransformId.packBytes, packHeader(src.length, bits, 1)),
    ]);

// Groups the records of [width] bytes in [src] by byte position, then
// stores the result with [_autoPlan] in one stream, or each position in a
// stream of its own, whichever is smaller.
Plan _recordPlan(Uint8List src, int width, int level) {
  final transposed = transposeBytes(src, width);
  final whole = _autoPlan(transposed, 5, level).then([
    (TransformId.fromStruct, varint(src.length ~/ width)),
    (TransformId.transpose, const []),
    (TransformId.toStruct, const []),
  ]);
  // The split and its conversion take two nodes, each column at least one.
  // Splitting what already compresses 16 times gains little, and what does
  // not compress at all, nothing.
  if (width < 2 ||
      width > _maxNodes - 2 ||
      whole.size * 16 <= src.length ||
      whole.size >= src.length) {
    return whole;
  }
  final split = columnPlan(
    transposed,
    width,
    (data, nodes) => autoColumnPlan(data, nodes, level),
    min(8, (_maxNodes - 2) ~/ width),
  );
  return split != null && split.size < whole.size ? split : whole;
}

// Compresses [src] with LZ4.
Plan _lz4Plan(Uint8List src) =>
    Plan(compressLz4(src), [(TransformId.lz4, varint(src.length))]);
