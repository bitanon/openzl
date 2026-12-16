// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show min;
import 'dart:typed_data';

import '../algorithms/delta.dart';
import '../algorithms/delta64.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Blocks below this size skip Zstandard, whose setup outweighs its gain.
const zstdMinimum = 256;

// Blocks below this size try Zstandard on the bytes only.
const _numericMinimum = 4096;

// The leading bytes of a larger block that rank the chains.
const _sampleSize = 16384;

/// Plans one column of a block split by byte position, in at most the
/// given number of nodes.
typedef ColumnPlanner = Plan Function(Uint8List column, int maxNodes);

/// Ways to reshape a block, and how many nodes undo each. The column
/// chains also take the nodes of each column.
enum _Chain {
  bytes(1),
  transposed(4),
  deltas(5),
  transposedDeltas(7),
  columns(2),
  columnDeltas(5);

  const _Chain(this.nodes);

  final int nodes;

  bool get split => this == columns || this == columnDeltas;
}

/// The smallest plan for [src] that reshapes it for Zstandard, or splits
/// its integers into columns, if it is a sixteenth smaller than [best]
/// bytes, and smaller than [below] if given: these plans decode slower
/// than the ones they replace. Plans take at most [maxNodes] nodes and
/// compress at Zstandard [level].
///
/// With [integers], integers of the width that [numericWidth] finds are
/// also tried transposed, as ZigZag deltas, or both, and as columns of
/// their bytes or of the bytes of their deltas, each stored as [columns]
/// plans it. A block larger than the sample is compressed in full with the
/// chain that does best on its start, a split only if it does better by a
/// sixteenth, and then with the best chain for Zstandard too: Zstandard
/// finds more repeats in a whole block than in its start.
Plan? reshapePlan(
  Uint8List src,
  int best,
  int maxNodes,
  int level,
  ColumnPlanner columns, {
  bool integers = true,
  int? below,
}) {
  final width =
      integers && src.length >= _numericMinimum ? numericWidth(src) : 0;
  // Bytes that neither LZ4 nor bit packing shrank look random: Zstandard
  // would find nothing either.
  if (width == 0 && best >= src.length) {
    return null;
  }
  final chains = [
    for (final chain in _Chain.values)
      if (width != 0 || chain == _Chain.bytes)
        if (_columnNodes(chain, width, maxNodes) > 0) chain,
  ];
  final target = min(best - best ~/ 16, below ?? best);
  final whole = src.length <= _sampleSize;
  final sample = whole ? src : Uint8List.sublistView(src, 0, _sampleSize);
  Plan? plan(Uint8List data, _Chain chain) => _plan(
      data, chain, width, level, columns, _columnNodes(chain, width, maxNodes));
  // The best chain for Zstandard, which on the bytes always gives a plan,
  // and the best split.
  var zstd = plan(sample, _Chain.bytes)!, zstdChain = _Chain.bytes;
  Plan? split;
  var splitChain = _Chain.bytes;
  for (final next in chains.skip(1)) {
    final candidate = plan(sample, next);
    if (candidate == null) {
      continue;
    }
    if (next.split) {
      if (split == null || candidate.size < split.size) {
        split = candidate;
        splitChain = next;
      }
    } else if (candidate.size < zstd.size) {
      zstd = candidate;
      zstdChain = next;
    }
  }
  // A split must win a sample by a sixteenth: Zstandard finds more repeats
  // in a whole block than in its start.
  final margin = whole ? 0 : zstd.size ~/ 16;
  final splits = split != null && split.size < zstd.size - margin;
  final top = splits ? split : zstd;
  if (whole) {
    return top.size < target ? top : null;
  }
  // Only a chain whose sample promises the target runs on the whole block.
  if (top.size * src.length >= target * sample.length) {
    return null;
  }
  var full = plan(src, splits ? splitChain : zstdChain);
  if (splits) {
    final other = plan(src, zstdChain)!;
    if (full == null || other.size < full.size) {
      full = other;
    }
  }
  return full != null && full.size < target ? full : null;
}

// The nodes each column of [chain] may take within [maxNodes], at most
// eight, or 0 if [chain] does not fit. Chains without columns take 1 when
// they fit.
int _columnNodes(_Chain chain, int width, int maxNodes) {
  final left = maxNodes - chain.nodes;
  if (!chain.split) {
    return left >= 0 ? 1 : 0;
  }
  final each = left ~/ width;
  return each > 8 ? 8 : each;
}

/// The integer width, 2, 4 or 8, whose first 32 deltas need the smallest
/// share of their bits, at most three quarters, or 0 when none does.
int numericWidth(Uint8List src) {
  var width = 0;
  var share = 0.75;
  for (final w in const [8, 4, 2]) {
    if (src.length % w != 0) {
      continue;
    }
    final bits = w == 8 ? deltaSpanBits64(src, 32) : _spanBits(src, w);
    if (bits / (8 * w) <= share) {
      share = bits / (8 * w);
      width = w;
    }
  }
  return width;
}

int _spanBits(Uint8List src, int width) {
  final (lo, hi) = deltaRange(src, width, 32);
  return (hi - lo).bitLength;
}

// Compresses [src] at [level], reshaped by [chain] for integers of [width]
// bytes. Each column of a split takes the plan [columns] gives it in
// [nodes] nodes; null if the split would pass the work limit.
Plan? _plan(
  Uint8List src,
  _Chain chain,
  int width,
  int level,
  ColumnPlanner columns,
  int nodes,
) {
  const zstd = (TransformId.zstd, <int>[]);
  switch (chain) {
    case _Chain.columns:
      return columnPlan(transposeBytes(src, width), width, columns, nodes);
    case _Chain.columnDeltas:
      final deltas = transposeBytes(_deltas(src, width), width);
      return _split(deltas, src.length, width, columns, nodes, [
        (TransformId.numToStruct, const []),
        (TransformId.zigzag, const []),
        (TransformId.delta, src.sublist(0, width)),
        (TransformId.toNum, const []),
      ]);
    case _Chain.bytes:
      return Plan(compressZstd(src, level), const [zstd]);
    case _Chain.transposed:
      return Plan(compressZstd(transposeBytes(src, width), level), [
        zstd,
        (TransformId.fromStruct, varint(src.length ~/ width)),
        (TransformId.transpose, const []),
        (TransformId.toStruct, const []),
      ]);
    case _Chain.deltas:
      return Plan(compressZstd(_deltas(src, width), level), [
        zstd,
        (TransformId.fromNum, [width.bitLength - 1]),
        (TransformId.zigzag, const []),
        (TransformId.delta, src.sublist(0, width)),
        (TransformId.toNum, const []),
      ]);
    case _Chain.transposedDeltas:
      final deltas = transposeBytes(_deltas(src, width), width);
      return Plan(compressZstd(deltas, level), [
        zstd,
        (TransformId.fromStruct, varint(src.length ~/ width - 1)),
        (TransformId.transpose, const []),
        (TransformId.numToStruct, const []),
        (TransformId.zigzag, const []),
        (TransformId.delta, src.sublist(0, width)),
        (TransformId.toNum, const []),
      ]);
  }
}

/// Stores each of the [width] columns of [transposed], records grouped by
/// byte position, in a stream of its own as [columns] plans it in [nodes]
/// nodes, and joins them into records. Null if decoding would spend more
/// than a frame of the block's size may.
Plan? columnPlan(
  Uint8List transposed,
  int width,
  ColumnPlanner columns,
  int nodes,
) =>
    _split(transposed, transposed.length, width, columns, nodes, const [
      (TransformId.toStruct, []),
    ]);

// Splits [transposed] as [columnPlan] does, followed by [after], for a
// block of [length] bytes.
//
// The work limit covers a whole frame, but only its last block can be
// shorter than 1 MiB, and longer blocks spend at most six times their size
// plus 384 KiB, far below their share.
Plan? _split(
  Uint8List transposed,
  int length,
  int width,
  ColumnPlanner columns,
  int nodes,
  List<PlanNode> after,
) {
  final count = transposed.length ~/ width;
  final plans = [
    for (var c = 0; c < width; c++)
      columns(
        Uint8List.sublistView(transposed, c * count, (c + 1) * count),
        nodes,
      ),
  ];
  final id = switch (width) {
    2 => TransformId.transposeSplit2,
    4 => TransformId.transposeSplit4,
    8 => TransformId.transposeSplit8,
    _ => TransformId.transposeSplit,
  };
  final plan = Plan.join((id, const []), plans, after);
  return plan.work(length) <= WorkBudget.limit(length) ? plan : null;
}

// The ZigZag deltas of the integers of [width] bytes in [src], as bytes.
Uint8List _deltas(Uint8List src, int width) => width == 8
    ? zigzagDeltas64(src)
    : narrowWords(zigzagDeltas(src, width).$1, width);
