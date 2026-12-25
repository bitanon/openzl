// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' show ln2, log, min;
import 'dart:typed_data';

import '../algorithms/delta.dart';
import '../algorithms/delta64.dart';
import '../algorithms/lz4.dart';
import '../algorithms/transpose.dart';
import '../algorithms/zstd.dart';
import '../core/format.dart';
import '../core/limits.dart';
import '../core/writer.dart';
import 'plan.dart';

/// Blocks below this size skip Zstandard, whose setup outweighs its gain.
const zstdMinimum = 256;

/// The default level, up to which speed counts beside size where Zstandard
/// comes close to another plan. Above it, the smaller plan wins.
const fastLevel = 3;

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
/// plans it. Integers that differ as widely as they range, such as most
/// floats, are tried only as columns of their bytes, of the width that
/// [columnWidth] finds. A block larger than the sample is compressed in
/// full with the chain that does best on its start, a split only if it
/// does better by a sixteenth, or at all above [fastLevel], and then with
/// the best chain for Zstandard too: Zstandard finds more repeats in a
/// whole block than in its start. How many more, the [lz4] bytes that LZ4
/// takes for the whole block tell, if given. A caller with another plan at
/// hand gives its size as [rival], asked for only then: what LZ4 tells must
/// promise less than that too. The start of bytes grouped by position is
/// always unlike the rest, and their split often smaller.
Plan? reshapePlan(
  Uint8List src,
  int best,
  int maxNodes,
  int level,
  ColumnPlanner columns, {
  bool integers = true,
  int? below,
  int? lz4,
  int? Function()? rival,
}) {
  final target = min(best - best ~/ 16, below ?? best);
  final numeric = integers && src.length >= _numericMinimum;
  var width = numeric ? numericWidth(src) : 0;
  // Their differences take as many bits as the integers, but a column of
  // their bytes may still repeat few values, as the exponents of floats do.
  final wide = numeric && width == 0;
  if (wide) {
    width = columnWidth(src, target);
  }
  // Bytes that neither LZ4 nor bit packing shrank look random: Zstandard
  // would find nothing either.
  if (width == 0 && best >= src.length) {
    return null;
  }
  final chains = [
    for (final chain in _Chain.values)
      if (chain == _Chain.bytes ||
          width != 0 && (!wide || chain == _Chain.columns))
        if (_columnNodes(chain, width, maxNodes) > 0) chain,
  ];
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
  // in a whole block than in its start. Above [fastLevel] any lead will do,
  // since both then run on the whole block.
  final margin = whole || level > fastLevel ? 0 : zstd.size ~/ 16;
  final splits = split != null && split.size < zstd.size - margin;
  if (whole) {
    final top = splits ? split : zstd;
    return top.size < target ? top : null;
  }
  // Only a chain whose sample promises the target runs on the whole block.
  bool promises(Plan plan) => plan.size * src.length < target * sample.length;
  final splitRuns = splits && promises(split);
  var full = splitRuns ? plan(src, splitChain) : null;
  // Zstandard runs beside a split too, but on integers that differ widely,
  // which seldom repeat, only if it promises the target itself.
  if (promises(zstd) ||
      splitRuns && !wide ||
      lz4 != null &&
          _gainsLater(
              sample, src.length, lz4, zstd.size, target, level, rival)) {
    final other = plan(src, zstdChain)!;
    if (full == null || other.size < full.size) {
      full = other;
    }
  }
  return full != null && full.size < target ? full : null;
}

// Whether Zstandard may take fewer than [target] bytes, and fewer than
// [rival] if given, for a block of [length], though the [size] it took for
// the [sample] promises more. The start of a block may be a header, or too
// short to hold what repeats. LZ4 took [lz4] for the block: Zstandard should
// gain as much over the sample. A gain below an eighth seldom pays for its
// time, so it counts only above [fastLevel]. Past an eighth, the sample is
// so unlike the block that it may not tell by how much Zstandard leads:
// three sixteenths or more as a rule.
bool _gainsLater(
  Uint8List sample,
  int length,
  int lz4,
  int size,
  int target,
  int level,
  int? Function()? rival,
) {
  final near = compressLz4(sample).length;
  final gains = lz4 * sample.length * 8 < near * length * 7;
  bool below(int target) =>
      (gains || level > fastLevel) && size * lz4 < target * near ||
      gains && lz4 * 13 < target * 16;
  return below(target) && (rival == null || below(rival() ?? target));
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

/// The width, 4, 8 or 2, whose columns of bytes, coded each on its own,
/// promise [src] in fewer than [target] bytes, judged on its first 4 KiB
/// by the entropy of each column; or 0 when none does. Another width than
/// the first that promises must promise a thirty-second less, since its
/// extra columns cost tables and headers.
int columnWidth(Uint8List src, int target) {
  final n = src.length, length = n < _entropySample ? n : _entropySample;
  // How often each value occurs at each position modulo 8, which the
  // columns of every width add up: [length] is a multiple of each width
  // tried, as [n] is or 4 KiB.
  final counts = Uint32List(8 << 8);
  for (var i = 0; i < length; i++) {
    counts[(i & 7) << 8 | src[i]]++;
  }
  // k log k for the counts below 64, which most values of a sample take.
  final kLogK = Float64List(64);
  for (var k = 2; k < 64; k++) {
    kLogK[k] = k * log(k);
  }
  var width = 0;
  var estimate = target * length / n;
  for (final w in const [4, 8, 2]) {
    if (n % w != 0) {
      continue;
    }
    final size = _columnBytes(counts, length, w, kLogK);
    if (size < (width == 0 ? estimate : estimate - estimate / 32)) {
      estimate = size;
      width = w;
    }
  }
  return width;
}

// The leading bytes that judge the columns of each width.
const _entropySample = 4096;

// The bytes a sample of [length] bytes takes in [width] columns, each at
// its entropy, from the [counts] of its values at each position modulo 8.
// Unlike the collision entropy, which [entropyMayWin] bounds a whole block
// with, it does not take a column that mixes few and many values for one
// of few: the exponents of floats and their fractions. The entropy of a
// sample is biased low, the more so the fewer bytes a column holds; Miller
// and Madow's correction adds half a nat for each value a column holds but
// its first.
double _columnBytes(
  Uint32List counts,
  int length,
  int width,
  Float64List kLogK,
) {
  final m = length ~/ width;
  // In nats: m log m for each column, less k log k for each value.
  var nats = width * m * log(m);
  for (var c = 0; c < width; c++) {
    for (var s = 0; s < 256; s++) {
      var k = 0;
      for (var p = c; p < 8; p += width) {
        k += counts[p << 8 | s];
      }
      if (k != 0) {
        nats += 0.5 - (k < 64 ? kLogK[k] : k * log(k));
      }
    }
    nats -= 0.5;
  }
  return nats / ln2 / 8;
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
